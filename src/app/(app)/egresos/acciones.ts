"use server";

import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";
import { validarEgreso, type EntradaEgreso } from "@/lib/egresos-entrada";
import { UUID } from "@/lib/socios-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { leerTodo } from "./datos";
import type { Caja, Concepto, Fila, Fondo } from "./egresos";

export type Previo = { serie: string; numero: number; total: number; creado_por_email: string | null };
export type Egreso = { operacion_id: string; serie: string; numero: number; total: number; anulado: boolean };
// servicio = no sabemos si se registró (corte entre el servidor web y la base): la pantalla conserva la clave y pide revisar.
export type RespuestaEgreso =
  | { ok: true; egreso: Egreso }
  | { ok: false; motivo: "duplicado"; previo: Previo }
  | { ok: false; motivo: "entrada" | "negocio" | "permiso" | "sesion" | "servicio" | "recargar"; mensaje?: string; campo?: string };

// Como en /cobrar: un 42501 es falta de permiso solo si el servidor lo dice («tu rol no está habilitado…»); el resto (función sin permiso para el
// rol anónimo, «rol insuficiente») es una sesión vencida o sin acceso. Un token vencido también llega como PGRST30x.
const esSesion = (c: string, mensaje?: string) => c.startsWith("PGRST30") || (c === "42501" && !/tu rol no está habilitado/.test(mensaje ?? ""));

export async function registrarEgreso(clave: string, entrada: EntradaEgreso, aceptarDuplicado: boolean): Promise<RespuestaEgreso> {
  if (!UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarEgreso(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("registrar_egreso", { p_clave: clave, p_datos: v.datos, p_aceptar_duplicado: aceptarDuplicado === true });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    const { mensaje, esperado } = mensajeDeError(error);
    if (!esperado) {
      console.error(`registrar_egreso: ${c} ${error.message}`);
      return { ok: false, motivo: "servicio" };
    }
    if (error.hint === "recargar") return { ok: false, motivo: "recargar", mensaje };
    return { ok: false, motivo: c === "42501" ? "permiso" : "negocio", mensaje };
  }
  const r = data as { duplicado: boolean; previo?: Previo } & Partial<Egreso>;
  if (r.duplicado && r.previo) return { ok: false, motivo: "duplicado", previo: r.previo };
  return { ok: true, egreso: { operacion_id: r.operacion_id!, serie: r.serie!, numero: r.numero!, total: r.total!, anulado: r.anulado === true } };
}

// «¿Quedó registrado el egreso con esta clave?»: el servidor espera si el envío sigue en curso. null = no se registró.
export type RespuestaConsulta = { ok: true; egreso: Egreso | null } | { ok: false; motivo: "sesion" | "servicio" };

export async function consultarEgreso(clave: string): Promise<RespuestaConsulta> {
  if (!UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("egreso_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`egreso_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, egreso: data ? (data as Egreso) : null };
}

export type RespuestaLectura = { ok: true; cajas: Caja[]; lista: Fila[]; conceptos: Concepto[]; fondos: Fondo[] } | { ok: false; motivo: "sesion" | "servicio" };

// Relee saldos, lista, conceptos y fondos sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function leerEgresos(): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM")) return { ok: false, motivo: "sesion" };
  const supabase = await crearCliente();
  const r = await leerTodo(supabase, ctx.rol);
  if (r.ok) return r;
  console.error(`leerEgresos: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: esSesion(r.codigo ?? "") ? "sesion" : "servicio" };
}
