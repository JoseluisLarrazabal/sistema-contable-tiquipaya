import type { SupabaseClient } from "@supabase/supabase-js";

export type Tasa = { fecha: string; valor: number | null; ultima: { fecha: string; valor: number } | null };
export type Recepcion = { abierta: boolean; fecha: string; gestion: number | null; reanuda: string | null };
export type Fila = { operacion_id: string; serie: string; numero: number; persona: string | null; persona_codigo: string | null; placa: string | null; moneda: "BOB" | "USD"; total: number | string; anulado: boolean; created_at: string };
export type Lectura = { ok: true; lista: Fila[]; tasa: Tasa; recepcion: Recepcion } | { ok: false; codigo?: string; mensaje: string };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Lo que muestra la pantalla y puede cambiar: los ahorros de hoy (sin hoja) y la tasa del día, que hace falta para ahorrar en dólares.
export async function leerTodo(supabase: SupabaseClient, fecha?: string): Promise<Lectura> {
  const [lista, tasa] = await Promise.all([
    supabase.rpc("ahorros_de_hoy"), // la base decide el día y que AUX vea solo los suyos
    supabase.rpc("tipo_cambio_del_dia", fecha ? { p_fecha: fecha } : {}), // la del recibo, si viene del talonario
  ]);
  const falla = lista.error ?? tasa.error ?? recepcion.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return { ok: true, lista: (lista.data ?? []) as Fila[], tasa: tasa.data as Tasa, recepcion: recepcion.data as Recepcion };
}
