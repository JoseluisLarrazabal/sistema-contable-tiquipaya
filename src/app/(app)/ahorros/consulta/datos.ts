import type { SupabaseClient } from "@supabase/supabase-js";
import { leerTodas } from "@/lib/cobro-envio";
import type { Movimiento, Saldo } from "../acciones";

export type FilaCobertura = { moneda: string; dinero_ahorro: number | string; deuda_socios: number | string; cobertura: number | string | null; banco_configurado: boolean };

const falla = (que: string, error: { code?: string; message: string }) => {
  console.error(`ahorros/consulta ${que}: ${error.code ?? ""} ${error.message}`);
  return null;
};

// Un saldo por persona y vehículo, de todos. Por páginas: la API corta en 1000 filas y el total saldría de menos sin avisar.
export const leerSaldos = (supabase: SupabaseClient) =>
  leerTodas<Saldo>(async (desde, hasta) => {
    const { data, error } = await supabase.rpc("ahorro_por_vehiculo").range(desde, hasta);
    return error ? falla("saldos", error) : ((data ?? []) as Saldo[]);
  });

export async function leerCobertura(supabase: SupabaseClient): Promise<FilaCobertura[] | null> {
  const { data, error } = await supabase.rpc("ahorro_cobertura");
  return error ? falla("cobertura", error) : ((data ?? []) as FilaCobertura[]);
}

export async function leerMovimientos(supabase: SupabaseClient, persona: string, vehiculo: string | null): Promise<Movimiento[] | null> {
  // "sin": lo que no tiene vehículo; se filtra en la base, antes del tope de 200.
  const filtro = vehiculo === "sin" ? { p_sin_vehiculo: true } : vehiculo && { p_vehiculo: vehiculo };
  const { data, error } = await supabase.rpc("ahorro_movimientos", { p_persona: persona, ...filtro });
  return error ? falla("movimientos", error) : ((data ?? []) as Movimiento[]);
}
