"use server";

import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { mensajeDeError, MENSAJE_GENERICO } from "@/lib/errores";
import { UUID } from "@/lib/socios-entrada";
import { motivoAnulacion } from "@/lib/arqueo";

export type ReciboAnulable = {
  operacion_id: string; recibo: string; serie: string; concepto: string | null; semana: number | null; gestion: number | null;
  total: number | string; moneda: string; caja: string; fecha: string; hora: string; usuario: string | null;
  anulado: boolean; anulable: boolean; motivo_no: string | null;
};
export type Destino = { operacion: string } | { grupo: string };
export type RespuestaAnulables = { ok: true; recibos: ReciboAnulable[] } | { ok: false; error: string };
export type Anulado = { operacion_id: string; recibo: string; anulacion_id: string; anulacion_recibo: string };
export type RespuestaAnular = { ok: true; anulados: Anulado[] } | { ok: false; error: string };

// Cada acción se autoriza sola (el proxy no cubre las Server Actions). Qué se puede anular lo decide la base.
export async function recibosAnulables(destino: Destino): Promise<RespuestaAnulables> {
  await exigirRol("CON", "ADM");
  const id = "operacion" in destino ? destino.operacion : destino.grupo;
  if (!UUID.test(id)) return { ok: false, error: MENSAJE_GENERICO };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("recibos_anulables", "operacion" in destino ? { p_operacion: id } : { p_grupo: id });
  if (error) return { ok: false, error: mensajeDeError(error).mensaje };
  return { ok: true, recibos: data as ReciboAnulable[] };
}

export async function anularRecibos(ids: string[], motivo: string): Promise<RespuestaAnular> {
  await exigirRol("CON", "ADM");
  const m = motivoAnulacion(motivo);
  if (!m.ok) return { ok: false, error: m.error };
  if (!Array.isArray(ids) || ids.length < 1 || ids.length > 60 || ids.some((i) => !UUID.test(i))) return { ok: false, error: "Elige al menos un recibo." };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("anular_recibos", { p_operaciones: ids, p_motivo: m.motivo });
  if (error) {
    if (error.code === "42501" && /^(El recibo|Tu rol)/.test(error.message)) return { ok: false, error: error.message }; // el permiso se explica en claro
    const r = mensajeDeError(error);
    if (!r.esperado) console.error(`anular_recibos: ${error.code} ${error.message}`);
    return { ok: false, error: r.mensaje };
  }
  return { ok: true, anulados: data as Anulado[] };
}
