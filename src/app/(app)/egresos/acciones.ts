"use server";

import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";
import { esSesion } from "@/lib/envio-servidor";
import { validarEgreso, type EntradaEgreso } from "@/lib/egresos-entrada";
import type { Hecho, Previo } from "@/lib/envio-estado";
import { UUID } from "@/lib/socios-entrada";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { leerTodo } from "./datos";
import type { Caja, Concepto, Fila, Fondo } from "./egresos";

export type { Previo };
export type Egreso = Hecho;
// servicio = no sabemos si se registró (corte entre el servidor web y la base): la pantalla conserva la clave y pide revisar.
export type RespuestaEgreso =
  | { ok: true; egreso: Egreso }
  | { ok: false; motivo: "duplicado"; previo: Previo }
  | { ok: false; motivo: "entrada" | "negocio" | "permiso" | "sesion" | "servicio" | "recargar"; mensaje?: string; campo?: string };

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
    if (esSesion(c)) return { ok: false, motivo: "sesion" };
    console.error(`egreso_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, egreso: data ? (data as Egreso) : null };
}

export type RespuestaLectura = { ok: true; cajas: Caja[]; lista: Fila[]; conceptos: Concepto[]; fondos: Fondo[] } | { ok: false; motivo: "sesion" | "servicio" };

// Relee saldos, lista, conceptos y fondos sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function leerEgresos(): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || !LECTURA.includes(ctx.rol)) return { ok: false, motivo: "sesion" };
  const supabase = await crearCliente();
  const r = await leerTodo(supabase, ctx.rol);
  if (r.ok) return r;
  console.error(`leerEgresos: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: esSesion(r.codigo ?? "") ? "sesion" : "servicio" };
}

// Lectura de egresos por período (mes a mes) para exportar y revisar.
export async function leerEgresosPeriodo(desde: string, hasta: string): Promise<{ ok: true; lista: Fila[] } | { ok: false; motivo: "sesion" | "servicio" }> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || !LECTURA.includes(ctx.rol)) return { ok: false, motivo: "sesion" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("egresos_por_periodo", { p_desde: desde, p_hasta: hasta });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`egresos_por_periodo: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  return { ok: true, lista: ((data ?? []) as any[]).map((r) => ({ ...r, total: Number(r.total), cantidad: r.cantidad !== null && r.cantidad !== undefined ? Number(r.cantidad) : undefined })) };
}

export async function crearConceptoRapido(nombre: string, naturaleza: string, serie: string): Promise<{ ok: true; codigo: string; nombre: string } | { ok: false; error: string }> {
  const n = nombre.trim();
  if (!n || n.length > 80) return { ok: false, error: "Nombre inválido." };
  const supabase = await crearCliente();
  const base = n.toUpperCase().replace(/[^A-Z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 14) || "CONCEPTO";
  let codigo = base;
  let i = 2;
  while (i < 100) {
    const { data } = await supabase.from("v_conceptos").select("codigo").eq("codigo", codigo).maybeSingle();
    if (!data) break;
    codigo = `${base.slice(0, 16)}-${i}`.slice(0, 20);
    i++;
  }
  if (i >= 100) return { ok: false, error: "No se pudo generar código." };
  const { error } = await supabase.rpc("guardar_concepto", {
    p_codigo: codigo, p_nombre: n, p_naturaleza: naturaleza, p_serie: serie, p_fondo: null,
    p_exige_persona: false, p_activo: true, p_importe_libre: true,
    p_roles: ["ADM", "CON"], p_precio_estable: false, p_crear: true, p_moneda: "BOB",
  });
  if (error) {
    const m = mensajeDeError(error);
    if (!m.esperado) console.error(`egresos: ${error.code} ${error.message}`);
    return { ok: false, error: m.mensaje };
  }
  return { ok: true, codigo, nombre: n };
}
