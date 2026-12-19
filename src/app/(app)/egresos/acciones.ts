"use server";

import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";
import { validarEgreso, type EntradaEgreso } from "@/lib/egresos-entrada";
import { UUID } from "@/lib/socios-entrada";
import { leerSaldosYLista } from "./datos";
import type { Caja, Fila } from "./egresos";

export type Previo = { serie: string; numero: number; total: number; creado_por_email: string | null };
export type Egreso = { operacion_id: string; serie: string; numero: number; total: number; anulado: boolean };
// servicio = no sabemos si se registró (corte entre el servidor web y la base): la pantalla conserva la clave y pide revisar.
export type RespuestaEgreso =
  | { ok: true; egreso: Egreso }
  | { ok: false; motivo: "duplicado"; previo: Previo }
  | { ok: false; motivo: "entrada" | "negocio" | "permiso" | "sesion" | "servicio"; mensaje?: string; campo?: string };

export async function registrarEgreso(clave: string, entrada: EntradaEgreso, aceptarDuplicado: boolean): Promise<RespuestaEgreso> {
  if (!UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarEgreso(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("registrar_egreso", { p_clave: clave, p_datos: v.datos, p_aceptar_duplicado: aceptarDuplicado === true });
  if (error) {
    const c = error.code ?? "";
    const { mensaje, esperado } = mensajeDeError(error);
    if (!esperado) {
      console.error(`registrar_egreso: ${c} ${error.message}`);
      return { ok: false, motivo: "servicio" };
    }
    return { ok: false, motivo: c === "42501" ? "permiso" : c.startsWith("PGRST30") ? "sesion" : "negocio", mensaje };
  }
  const r = data as { duplicado: boolean; previo?: Previo } & Partial<Egreso>;
  if (r.duplicado && r.previo) return { ok: false, motivo: "duplicado", previo: r.previo };
  return { ok: true, egreso: { operacion_id: r.operacion_id!, serie: r.serie!, numero: r.numero!, total: r.total!, anulado: r.anulado === true } };
}

export type RespuestaRefresco = { ok: true; cajas: Caja[]; lista: Fila[] } | { ok: false; motivo: "sesion" | "servicio" };

// Relee saldos y lista de hoy sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function refrescarEgresos(): Promise<RespuestaRefresco> {
  const supabase = await crearCliente();
  const r = await leerSaldosYLista(supabase);
  if (r.ok) return r;
  console.error(`refrescarEgresos: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: r.codigo === "42501" || r.codigo?.startsWith("PGRST30") ? "sesion" : "servicio" };
}
