import type { SupabaseClient } from "@supabase/supabase-js";
import { leerCajas, type CajaCobro } from "@/lib/cajas-cobro";
import type { Plazos } from "@/lib/plazos";
import type { TasaDia } from "@/lib/tasa";

export type Tasa = TasaDia;

export type DeHoy = { operacion_id: string; serie: string; numero: number; persona: string | null; placa: string | null; moneda: "BOB" | "USD"; total: number | string; anulado: boolean };
export type Registro = { hoy: DeHoy[] | null; cierre: Plazos["ahorro"]; cajas: CajaCobro[] | null };

// Para «Registrar»: los ahorros de hoy sin hoja, si la recepción está cerrada y las cajas. fecha y cobro: cuando viene del talonario.
// Nunca falla entera: la pantalla se monta igual y no pierde la clave de un envío sin respuesta.
export async function leerRegistro(supabase: SupabaseClient, fecha?: string, cobro?: string): Promise<Registro> {
  const [hoy, plazos, cajas] = await Promise.all([
    supabase.rpc("ahorros_de_hoy"), // la base decide el día y que AUX vea solo los suyos
    supabase.rpc("avisos_plazo", fecha ? { p_fecha: fecha } : {}),
    leerCajas(supabase, cobro),
  ]);
  for (const e of [hoy.error, plazos.error]) if (e) console.error(`ahorros: ${e.code} ${e.message}`);
  const a = (plazos.data as Plazos | null)?.ahorro ?? null;
  return { hoy: hoy.error ? null : ((hoy.data ?? []) as DeHoy[]), cierre: a?.cerrado ? a : null, cajas };
}
