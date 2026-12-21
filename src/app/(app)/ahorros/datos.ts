import type { SupabaseClient } from "@supabase/supabase-js";

export type Tasa = { fecha: string; valor: number | null; ultima: { fecha: string; valor: number } | null };
export type Fila = { operacion_id: string; serie: string; numero: number; persona: string | null; persona_codigo: string | null; placa: string | null; moneda: "BOB" | "USD"; total: number | string; anulado: boolean; created_at: string };
export type Lectura = { ok: true; lista: Fila[]; tasa: Tasa } | { ok: false; codigo?: string; mensaje: string };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Lo que muestra la pantalla y puede cambiar: los ahorros de hoy (sin hoja) y la tasa del día, que hace falta para ahorrar en dólares.
export async function leerTodo(supabase: SupabaseClient): Promise<Lectura> {
  const [lista, tasa] = await Promise.all([
    supabase.from("v_ahorros").select("operacion_id, serie, numero, persona, persona_codigo, placa, moneda, total, anulado, created_at").eq("dia", hoyContable()).order("created_at", { ascending: false }).limit(50),
    supabase.rpc("tipo_cambio_del_dia"),
  ]);
  const falla = lista.error ?? tasa.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return { ok: true, lista: (lista.data ?? []) as Fila[], tasa: tasa.data as Tasa };
}
