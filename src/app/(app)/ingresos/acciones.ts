"use server";

import { crearCliente } from "@/lib/supabase/server";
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
