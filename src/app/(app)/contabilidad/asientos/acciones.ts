"use server";

import { revalidatePath } from "next/cache";
import { validarAsiento, type EntradaAsiento } from "@/lib/asientos-entrada";
import { esSesion, fallaDeRpc } from "@/lib/envio-servidor";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { validarMotivo } from "@/lib/obligaciones-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import type { RespuestaConsulta, RespuestaDoc } from "../../cuentas/acciones";
import { leerAsientos, leerOpciones, type AsientoLista, type Opciones } from "./datos";

// Cada acción se autoriza sola (el proxy no cubre las Server Actions) y valida la entrada; las reglas de negocio las decide la base.

// Lo que responde la base, con los nombres que usa el envío compartido (use-envio.tsx).
export type DocAsiento = {
  asiento_id: string; fecha: string; importe: number; anulado: boolean;
  movimiento_id: string; operacion_id: null; serie: null; numero: null; asiento_numero: number;
};
type DeLaBase = { asiento_id: string; numero: number; fecha: string; importe: number; anulado: boolean };
const doc = (d: DeLaBase): DocAsiento => ({
  asiento_id: d.asiento_id, fecha: d.fecha, importe: d.importe, anulado: d.anulado,
  movimiento_id: d.asiento_id, operacion_id: null, serie: null, numero: null, asiento_numero: d.numero,
});

async function rol() {
  const ctx = await obtenerContexto();
  return ctx.tipo === "ok" ? ctx.rol : null;
}

export async function registrarAsiento(clave: string, entrada: EntradaAsiento): Promise<RespuestaDoc<DocAsiento>> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false, motivo: r ? "permiso" : "sesion", mensaje: r ? "Tu cuenta ya no tiene permiso para registrar asientos." : undefined };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarAsiento(entrada, hoyIso());
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await (await crearCliente()).rpc("registrar_asiento_manual", { p_clave: clave, p_datos: v.datos });
  if (error) return fallaDeRpc("registrar_asiento_manual", error);
  revalidatePath("/contabilidad", "layout");
  return { ok: true, doc: doc(data as DeLaBase) };
}

// «¿Quedó registrado el envío con esta clave?»: el servidor espera si sigue en curso. doc null = no se registró.
export async function consultarAsiento(clave: string): Promise<RespuestaConsulta<DocAsiento>> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false, motivo: "sesion" };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("asiento_manual_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`asiento_manual_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  if (data) revalidatePath("/contabilidad", "layout");
  return { ok: true, doc: data ? doc(data as DeLaBase) : null };
}

export async function releerOpciones(): Promise<{ ok: true; opciones: Opciones } | { ok: false }> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false };
  try {
    return { ok: true, opciones: await leerOpciones(await crearCliente()) };
  } catch (e) {
    console.error("opciones de asientos:", e);
    return { ok: false };
  }
}

// La tasa contable registrada de una fecha; null = falta registrarla.
export async function releerTasa(fecha: string): Promise<{ ok: true; valor: number | null } | { ok: false }> {
  const r = await rol();
  if ((r !== "CON" && r !== "ADM") || typeof fecha !== "string" || !fechaReal(fecha)) return { ok: false };
  const { data, error } = await (await crearCliente()).rpc("tipo_cambio_del_dia", { p_fecha: fecha });
  if (error) {
    console.error(`tipo_cambio_del_dia: ${error.code ?? ""} ${error.message}`);
    return { ok: false };
  }
  return { ok: true, valor: (data as { valor: number | null }).valor };
}

export async function releerAsientos(mes: string): Promise<{ ok: true; asientos: AsientoLista[] } | { ok: false }> {
  const r = await rol();
  if ((r !== "CON" && r !== "ADM") || typeof mes !== "string" || !fechaReal(`${mes}-01`)) return { ok: false };
  try {
    return { ok: true, asientos: await leerAsientos(await crearCliente(), mes) };
  } catch (e) {
    console.error("asientos manuales:", e);
    return { ok: false };
  }
}

// CON solo lo de hoy y ADM cualquiera: lo decide la base.
export async function anularAsientoManual(asiento: string, motivo: string): Promise<{ ok: true } | { ok: false; error: string }> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false, error: "Tu sesión terminó o tu cuenta ya no tiene acceso." };
  const m = validarMotivo(motivo);
  if (!m.ok) return { ok: false, error: m.error };
  if (typeof asiento !== "string" || !UUID.test(asiento)) return { ok: false, error: "Recarga la página e intenta de nuevo." };
  const { error } = await (await crearCliente()).rpc("anular_asiento_manual", { p_asiento_id: asiento, p_motivo: m.v });
  if (error) {
    if (error.code === "42501" && /^solo el administrador/.test(error.message)) return { ok: false, error: "Solo el administrador anula un asiento de otro día." }; // no es la sesión
    const f = fallaDeRpc("anular_asiento_manual", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : "No se pudo anular. Recarga la página y revisa antes de repetirlo.") };
  }
  revalidatePath("/contabilidad", "layout");
  return { ok: true };
}
