import type { SupabaseClient } from "@supabase/supabase-js";
import type { Plazos } from "@/lib/plazos";
import { leerCajas, type CajaCobro } from "@/lib/cajas-cobro";
import { tasaDelDia } from "@/lib/tasa";

export type Tasa = { fecha: string; valor: number | null; ultima: { fecha: string; valor: number } | null };
export type Fila = { operacion_id: string; serie: string; numero: number; persona: string | null; persona_codigo: string | null; placa: string | null; moneda: "BOB" | "USD"; total: number | string; anulado: boolean; created_at: string };
export type Lectura = { ok: true; lista: Fila[]; tasa: Tasa; plazos: Plazos; cajas: CajaCobro[] | null } | { ok: false; codigo?: string; mensaje: string };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Lo que muestra la pantalla y puede cambiar: los ahorros de hoy (sin hoja) y la tasa del día, que hace falta para ahorrar en dólares.
export async function leerTodo(supabase: SupabaseClient, fecha?: string, cobro?: string): Promise<Lectura> {
  const [lista, tasa, plazos, cajas] = await Promise.all([
    supabase.rpc("ahorros_de_hoy"), // la base decide el día y que AUX vea solo los suyos
    tasaDelDia(supabase, fecha), // la del recibo, si viene del talonario
    supabase.rpc("avisos_plazo", fecha ? { p_fecha: fecha } : {}),
    leerCajas(supabase, cobro),
  ]);
  const falla = lista.error ?? tasa.error ?? plazos.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return { ok: true, lista: (lista.data ?? []) as Fila[], tasa: tasa.data as Tasa, plazos: plazos.data as Plazos, cajas };
}
