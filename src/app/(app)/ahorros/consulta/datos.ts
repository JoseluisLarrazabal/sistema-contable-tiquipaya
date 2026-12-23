import type { SupabaseClient } from "@supabase/supabase-js";

export type SaldoPersona = { moneda: string; saldo: number | string };
export type Movimiento = { operacion_id: string; fecha: string; serie: string; numero: number; moneda: string; importe: number | string; anulado: boolean };
export type FilaGeneral = { persona_id: string; persona: string; persona_codigo: string | null; moneda: string; saldo: number | string };
export type FilaCobertura = { moneda: string; dinero_ahorro: number | string; deuda_socios: number | string; cobertura: number | string | null; banco_configurado: boolean };

export type LecturaGeneral = { ok: true; filas: FilaGeneral[] } | { ok: false; codigo?: string; mensaje: string };
export type LecturaCobertura = { ok: true; filas: FilaCobertura[] } | { ok: false; codigo?: string; mensaje: string };
export type LecturaSaldo = { ok: true; saldos: SaldoPersona[] } | { ok: false; codigo?: string; mensaje: string };
export type LecturaMovs = { ok: true; movs: Movimiento[] } | { ok: false; codigo?: string; mensaje: string };

export async function leerGeneral(supabase: SupabaseClient): Promise<LecturaGeneral> {
  const { data, error } = await supabase.rpc("ahorro_general");
  if (error) return { ok: false, codigo: error.code, mensaje: error.message };
  return { ok: true, filas: (data ?? []) as FilaGeneral[] };
}

export async function leerCobertura(supabase: SupabaseClient): Promise<LecturaCobertura> {
  const { data, error } = await supabase.rpc("ahorro_cobertura");
  if (error) return { ok: false, codigo: error.code, mensaje: error.message };
  return { ok: true, filas: (data ?? []) as FilaCobertura[] };
}

export async function leerSaldoPersona(supabase: SupabaseClient, persona: string): Promise<LecturaSaldo> {
  const { data, error } = await supabase.rpc("ahorro_de_persona", { p_persona: persona });
  if (error) return { ok: false, codigo: error.code, mensaje: error.message };
  return { ok: true, saldos: (data ?? []) as SaldoPersona[] };
}

export async function leerMovsPersona(supabase: SupabaseClient, persona: string): Promise<LecturaMovs> {
  const { data, error } = await supabase.rpc("ahorro_movimientos", { p_persona: persona });
  if (error) return { ok: false, codigo: error.code, mensaje: error.message };
  return { ok: true, movs: (data ?? []) as Movimiento[] };
}
