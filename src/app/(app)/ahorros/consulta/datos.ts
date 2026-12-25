import type { SupabaseClient } from "@supabase/supabase-js";
import { leerTodas } from "@/lib/cobro-envio";

export type Movimiento = { operacion_id: string; fecha: string; serie: string; numero: number; moneda: string; importe: number | string; anulado: boolean; fuera_plazo: string | null };
export type FilaGeneral = { persona_id: string; persona: string; persona_codigo: string | null; moneda: string; saldo: number | string };
export type FilaCobertura = { moneda: string; dinero_ahorro: number | string; deuda_socios: number | string; cobertura: number | string | null; banco_configurado: boolean };

const falla = (que: string, error: { code?: string; message: string }) => {
  console.error(`ahorros/consulta ${que}: ${error.code ?? ""} ${error.message}`);
  return null;
};

// Por páginas: la API corta en 1000 filas y el total saldría de menos sin avisar.
export const leerGeneral = (supabase: SupabaseClient) =>
  leerTodas<FilaGeneral>(async (desde, hasta) => {
    const { data, error } = await supabase.rpc("ahorro_general").range(desde, hasta);
    return error ? falla("general", error) : ((data ?? []) as FilaGeneral[]);
  });

export async function leerCobertura(supabase: SupabaseClient): Promise<FilaCobertura[] | null> {
  const { data, error } = await supabase.rpc("ahorro_cobertura");
  return error ? falla("cobertura", error) : ((data ?? []) as FilaCobertura[]);
}

export async function leerMovimientos(supabase: SupabaseClient, persona: string): Promise<Movimiento[] | null> {
  const { data, error } = await supabase.rpc("ahorro_movimientos", { p_persona: persona });
  return error ? falla("movimientos", error) : ((data ?? []) as Movimiento[]);
}
