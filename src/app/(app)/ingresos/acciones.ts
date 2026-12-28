"use server";

import { crearCliente } from "@/lib/supabase/server";

export async function obtenerTasaBCB(): Promise<number | null> {
  try {
    const r = await fetch("https://apibcb.cucu.bo/api/v1/tc/usd", { cache: "no-store" });
    if (!r.ok) return null;
    const j = (await r.json()) as { tc_oficial?: { valor?: number } };
    const v = j?.tc_oficial?.valor;
    return typeof v === "number" && Number.isFinite(v) ? v : null;
  } catch {
    return null;
  }
}
import { mensajeDeError } from "@/lib/errores";
import { esSesion } from "@/lib/envio-servidor";
import { validarIngreso, type EntradaIngreso } from "@/lib/ingresos-entrada";
import type { Hecho, Previo } from "@/lib/envio-estado";
import { UUID } from "@/lib/socios-entrada";
import { esFechaReal } from "@/lib/cobro-entrada";
import { conPapel, papelValido, type Papel } from "@/lib/contingencia";
import { obtenerContexto } from "@/lib/sesion";
import { leerTodo, type Lectura } from "./datos";

export type { Previo };
export type Ingreso = Hecho;
// servicio = no sabemos si se registró (corte entre el servidor web y la base): la pantalla conserva la clave y pide revisar.
export type RespuestaIngreso =
  | { ok: true; ingreso: Ingreso }
  | { ok: false; motivo: "duplicado"; previo: Previo }
  | { ok: false; motivo: "entrada" | "negocio" | "permiso" | "sesion" | "servicio" | "recargar" | "sin_tasa"; mensaje?: string; campo?: string };

export async function registrarIngreso(clave: string, entrada: EntradaIngreso, aceptarDuplicado: boolean, papel?: Papel | null): Promise<RespuestaIngreso> {
  if (!UUID.test(clave) || !papelValido(papel)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarIngreso(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc(...conPapel("registrar_ingreso", { p_clave: clave, p_datos: v.datos, p_aceptar_duplicado: aceptarDuplicado === true }, papel));
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    const { mensaje, esperado } = mensajeDeError(error);
    if (!esperado) {
      console.error(`registrar_ingreso: ${c} ${error.message}`);
      return { ok: false, motivo: "servicio" };
    }
    if (error.hint === "recargar") return { ok: false, motivo: "recargar", mensaje };
    if (error.hint === "sin_tasa") return { ok: false, motivo: "sin_tasa", mensaje };
    return { ok: false, motivo: c === "42501" ? "permiso" : "negocio", mensaje };
  }
  const r = data as { duplicado: boolean; previo?: Previo } & Partial<Ingreso>;
  if (r.duplicado && r.previo) return { ok: false, motivo: "duplicado", previo: r.previo };
  return { ok: true, ingreso: { operacion_id: r.operacion_id!, serie: r.serie!, numero: r.numero!, total: r.total!, anulado: r.anulado === true } };
}

// «¿Quedó registrado el ingreso con esta clave?»: el servidor espera si el envío sigue en curso. null = no se registró.
export type RespuestaConsulta = { ok: true; ingreso: Ingreso | null } | { ok: false; motivo: "sesion" | "servicio" };

export async function consultarIngreso(clave: string): Promise<RespuestaConsulta> {
  if (!UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ingreso_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c)) return { ok: false, motivo: "sesion" };
    console.error(`ingreso_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, ingreso: data ? (data as Ingreso) : null };
}

// Del socio (o del titular del vehículo): lo que ya pagó de la gestión anterior, la en curso y la siguiente; las multas que debe y si solo tiene
// vehículos sin Canastón. null = no se pudo consultar.
export type Requisitos = { gestion: number; anterior_en_sistema: boolean; multas: number; sin_canaston: boolean; pagados: { requisito: string; gestion: number; recibo: string | null }[] };

export async function consultarRequisitos(vehiculo: string, persona: string): Promise<Requisitos | null> {
  if ((vehiculo && !UUID.test(vehiculo)) || (persona && !UUID.test(persona))) return null;
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("requisitos_del_socio", { p_vehiculo: vehiculo || null, p_persona: persona || null });
  if (error) {
    console.error(`requisitos_del_socio: ${error.code ?? ""} ${error.message}`);
    return null;
  }
  return data as Requisitos;
}

export type RespuestaLectura = Extract<Lectura, { ok: true }> | { ok: false; motivo: "sesion" | "servicio" };

// Relee la lista, el catálogo y los fondos sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function leerIngresos(fecha?: string, cobro?: string): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok") return { ok: false, motivo: "sesion" };
  const supabase = await crearCliente();
  const r = await leerTodo(supabase, ctx.rol, esFechaReal(fecha ?? "") ? fecha : undefined, cobro);
  if (r.ok) return r;
  console.error(`leerIngresos: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: esSesion(r.codigo ?? "") ? "sesion" : "servicio" };
}

// Lectura de otros ingresos por período (mes a mes) para exportar y revisar.
export async function leerIngresosPeriodo(desde: string, hasta: string): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok") return { ok: false, motivo: "sesion" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ingresos_por_periodo", { p_desde: desde, p_hasta: hasta });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`ingresos_por_periodo: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  // Reusar la forma de Lectura: solo lista; conceptos/fondos/tasa no aplican.
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  return { ok: true, lista: ((data ?? []) as any[]).map((r) => ({ ...r, total: Number(r.total), cantidad: r.cantidad !== null && r.cantidad !== undefined ? Number(r.cantidad) : undefined })), conceptos: [], fondos: [], tasa: { fecha: "", valor: null, ultima: null } } as unknown as RespuestaLectura;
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
    if (!m.esperado) console.error(`ingresos: ${error.code} ${error.message}`);
    return { ok: false, error: m.mensaje };
  }
  return { ok: true, codigo, nombre: n };
}
