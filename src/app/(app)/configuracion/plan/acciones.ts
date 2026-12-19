"use server";

import { ConDetalle, crearAccion } from "@/lib/accion";
import { formatearFecha } from "@/lib/buscar";
import { codigo, Invalida, texto, uuid, vigenciaPlan } from "@/lib/configuracion-entrada";
import { ArchivoInvalido, leerPlan, MAX_BYTES } from "@/lib/plan-csv";

const accion = crearAccion("plan", "/configuracion", "CON", "ADM");
const MOSTRAR = 100;

export const crearPlan = accion(async (f, rpc) => {
  await rpc("crear_plan", { p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true) });
  return { ok: "Plan creado como borrador. Ahora importa sus cuentas." };
});

type FilaError = { fila: number; codigo: string | null; error: string };

// Revisar y aplicar leen el mismo archivo y llaman a la misma RPC; solo cambia p_aplicar. Al aplicar, la base vuelve a validar todo.
async function importar(f: FormData, rpc: (n: string, a: Record<string, unknown>) => Promise<unknown>, aplicar: boolean) {
  const plan = uuid(f, "plan");
  const archivo = f.get("archivo");
  if (!(archivo instanceof File) || archivo.size === 0) throw new Invalida("Elige el archivo CSV del plan.");
  if (/\.xlsx?$/i.test(archivo.name)) throw new Invalida("Eso es un archivo de Excel. En Excel usa «Guardar como» y elige «CSV UTF-8 (delimitado por comas)».");
  if (archivo.size > MAX_BYTES) throw new Invalida(`El archivo pesa ${Math.ceil(archivo.size / 1024)} KB y el máximo es ${MAX_BYTES / 1024} KB.`);
  const contenido = await archivo.text();
  if (contenido.includes("\uFFFD")) throw new Invalida("El archivo no está en UTF-8. En Excel usa «Guardar como» y elige «CSV UTF-8».");
  let lectura;
  try {
    lectura = leerPlan(contenido);
  } catch (e) {
    if (e instanceof ArchivoInvalido) throw new Invalida(e.message);
    throw e;
  }
  const mostrar = (l: string[], total: number) => (l.length > MOSTRAR ? [...l.slice(0, MOSTRAR), `…y ${total - MOSTRAR} más.`] : l);
  if (lectura.errores.length) throw new ConDetalle(`El archivo tiene ${lectura.errores.length} errores de forma. Corrígelos y vuelve a revisar: después se comprueban las reglas del plan (padres, clases, duplicados). No se guardó nada.`, mostrar(lectura.errores, lectura.errores.length));

  const err = (await rpc("importar_plan_cuentas", { p_plan_id: plan, p_filas: lectura.filas, p_aplicar: aplicar })) as FilaError[];
  if (err.length) {
    const lineas = err.map((e) => `Fila ${lectura.origen[e.fila - 1] ?? e.fila}${e.codigo ? ` · cuenta ${e.codigo}` : ""}: ${e.error}`);
    // La API devuelve como máximo 1000 filas: con más, el total real puede ser mayor.
    const n = err.length >= 1000 ? "1000 o más" : String(err.length);
    throw new ConDetalle(`El archivo tiene ${n} errores. No se guardó nada.`, mostrar(lineas, err.length));
  }
  const total = lectura.filas.length, mov = lectura.filas.filter((x) => x.imputable === true).length;
  return `${total} cuentas: ${mov} de movimiento y ${total - mov} de agrupación.`;
}

export const revisarPlan = accion(async (f, rpc) => ({ ok: `Revisión sin errores: ${await importar(f, rpc, false)} Todavía no se guardó nada.` }));
export const aplicarPlan = accion(async (f, rpc) => ({ ok: `Importado: ${await importar(f, rpc, true)} Ya puedes activar el plan.` }));

type SinResolver = { reglas: { concepto: string; sentido: string; moneda: string | null; cuenta: string }[]; cajas: { caja: string; cuenta: string }[] };

export const activarPlan = accion(async (f, rpc) => {
  const { plan, desde } = vigenciaPlan(f, "plan", "desde");
  const r = (await rpc("activar_plan", { p_plan_id: plan, p_vigente_desde: desde })) as SinResolver;
  const reglas = r.reglas.map((x) => `Concepto ${x.concepto} (${x.sentido}${x.moneda ? `, ${x.moneda}` : ""}): la cuenta ${x.cuenta} no sirve en este plan.`);
  const cajas = r.cajas.map((x) => `Caja ${x.caja}: la cuenta ${x.cuenta} no sirve en este plan.`);
  const base = `Plan activado: rige desde el ${formatearFecha(desde)}.`;
  if (!reglas.length && !cajas.length) return { ok: `${base} Todas las reglas contables y las cajas encuentran su cuenta.` };
  return {
    ok: `${base} Quedan ${reglas.length + cajas.length} sin resolver: no existen en el plan, no son de movimiento o están inactivas. Corrígelos antes de cobrar.`,
    detalle: [...reglas, ...cajas],
  };
});
