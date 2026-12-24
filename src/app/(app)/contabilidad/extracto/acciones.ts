"use server";

import { ConDetalle, crearAccion } from "@/lib/accion";
import { Invalida, texto, uuid } from "@/lib/configuracion-entrada";
import { ArchivoInvalido, huellaDe, leerExtracto, MAX_BYTES, type Lectura } from "@/lib/extracto-csv";

const accion = crearAccion("extracto", "/contabilidad/extracto", "CON", "ADM");
const MOSTRAR = 100;

type Rpc = (n: string, a: Record<string, unknown>) => Promise<unknown>;
type Aviso = { fila: number; mensaje: string };
// Lo que devuelve public.cargar_extracto.
type Res = { aplicado: boolean; caja: string; origen: string; guardadas: number; ya_estaban: number; errores: Aviso[]; avisos: Aviso[] };

const mostrar = (l: string[], total: number) => (l.length > MOSTRAR ? [...l.slice(0, MOSTRAR), `…y ${total - MOSTRAR} más.`] : l);

// Revisar y guardar leen lo mismo y llaman a la misma RPC; solo cambia p_aplicar. El contenido se manda como texto, así el archivo y lo
// escrito a mano pasan por el mismo camino, y la huella sale de ahí: cargar dos veces el mismo contenido no repite nada.
async function cargar(f: FormData, rpc: Rpc, aplicar: boolean): Promise<{ resumen: string; lineas: string[] }> {
  const caja = uuid(f, "caja", "Elige la cuenta de banco.");
  const origen = String(f.get("origen") ?? "").trim() || "escrito a mano";
  if (origen.length > 120) throw new Invalida("El nombre del archivo es demasiado largo.");
  const contenido = String(f.get("contenido") ?? "");
  if (!contenido.trim()) throw new Invalida("Elige el archivo CSV o escribe los movimientos a mano.");
  if (contenido.includes("\uFFFD")) throw new Invalida("El archivo no está en UTF-8. En Excel usa «Guardar como» y elige «CSV UTF-8».");
  if (contenido.length > MAX_BYTES) throw new Invalida(`Pesa ${Math.ceil(contenido.length / 1024)} KB y el máximo es ${MAX_BYTES / 1024} KB.`);

  // Solo lo escrito a mano trae tanda: cambia tras cada guardado, para que repetir un movimiento igual sea otro y no un reintento.
  const tanda = String(f.get("tanda") ?? "");
  let lectura: Lectura;
  try {
    lectura = leerExtracto(contenido, !!tanda);
  } catch (e) {
    if (e instanceof ArchivoInvalido) throw new Invalida(e.message);
    throw e;
  }
  if (lectura.total) {
    const n = lectura.parcial ? `${lectura.total} o más` : String(lectura.total);
    throw new ConDetalle(
      `Hay ${n} errores de forma. Corrígelos y vuelve a revisar: después la base comprueba fechas, importes y duplicados. No se guardó nada.`,
      mostrar(lectura.errores, lectura.total),
    );
  }

  const r = (await rpc("cargar_extracto", {
    p_caja_id: caja, p_origen: origen, p_filas: lectura.filas, p_aplicar: aplicar, p_huella: huellaDe(tanda + contenido), p_a_mano: !!tanda,
  })) as Res;
  // La base numera las filas sobre lo que recibió; la persona ve la hoja, que puede tener líneas en blanco.
  const linea = (a: Aviso) => `${tanda ? "Renglón" : "Fila"} ${lectura.origen[a.fila - 1] ?? a.fila}: ${a.mensaje}`;
  if (r.errores.length) throw new ConDetalle(`La base encontró ${r.errores.length} errores. No se guardó nada.`, mostrar(r.errores.map(linea), r.errores.length));
  return {
    resumen: aplicar
      ? `Movimientos guardados en ${r.caja}: ${r.guardadas}.${r.ya_estaban ? ` Ya estaban y no se repitieron: ${r.ya_estaban}.` : ""}`
      : `Movimientos leídos para ${r.caja}: ${lectura.filas.length}.${r.ya_estaban ? ` Ya estaban y no se repetirán: ${r.ya_estaban}.` : ""} Todavía no se guardó nada.`,
    lineas: [...lectura.avisos, ...r.avisos.map(linea)],
  };
}

export const revisarExtracto = accion(async (f, rpc) => {
  const r = await cargar(f, rpc, false);
  return { ok: r.resumen, detalle: r.lineas.length ? r.lineas : undefined, alerta: r.lineas.length > 0 };
});

export const aplicarExtracto = accion(async (f, rpc) => {
  const r = await cargar(f, rpc, true);
  return { ok: r.resumen, detalle: r.lineas.length ? r.lineas : undefined, alerta: r.lineas.length > 0 };
});

// Un movimiento mal cargado se anula con motivo; no se borra. El cambio queda en la bitácora.
export const anularExtractoMov = accion(async (f, rpc) => {
  await rpc("anular_extracto_mov", { p_id: uuid(f, "mov"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Movimiento anulado con motivo. No se borra: sigue en el extracto, marcado como anulado." };
});
