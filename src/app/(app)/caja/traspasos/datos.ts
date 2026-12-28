import type { SupabaseClient } from "@supabase/supabase-js";
import type { CajaTraspaso, Moneda } from "@/lib/tesoreria-entrada";
import { tasaDelDia } from "@/lib/tasa";

export type CajaSaldo = CajaTraspaso & { saldo: number };
export type Tasa = { fecha: string; valor: number | null; ultima: { fecha: string; valor: number } | null };
export type Fila = {
  operacion_id: string; dia: string; serie: string; numero: number; origen_nombre: string; destino_nombre: string; moneda_origen: Moneda; moneda_destino: Moneda;
  origen: string; destino: string; total: number | string; importe_destino: number | string; tc_real: number | string | null; referencia: string | null; glosa: string | null; anulado: boolean; created_at: string;
};
export type Lectura = { ok: true; cajas: CajaSaldo[]; lista: Fila[]; tasa: Tasa } | { ok: false; codigo?: string; mensaje: string };
type CajaDiaria = { codigo: string; nombre: string; tipo: string; moneda: Moneda; saldo_final: number | string };
type Uso = { codigo: string; uso: string | null };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Las cajas entre las que se puede traspasar, en cualquier moneda, cada una con su lado (ahorro o general).
export async function cajasDeTraspaso(supabase: SupabaseClient): Promise<{ cajas: CajaSaldo[] } | { codigo?: string; mensaje: string }> {
  const [r, u] = await Promise.all([supabase.rpc("caja_diaria"), supabase.from("v_cajas_catalogo").select("codigo, uso")]);
  const falla = r.error ?? u.error;
  if (falla) return { codigo: falla.code, mensaje: falla.message };
  const usos = new Map((u.data as Uso[]).map((x) => [x.codigo, x.uso]));
  return { cajas: (r.data as CajaDiaria[]).map((c) => ({ codigo: c.codigo, nombre: c.nombre, tipo: c.tipo, moneda: c.moneda, saldo: Number(c.saldo_final),
    lado: c.tipo === "ahorro" || usos.get(c.codigo) === "ahorro" ? "ahorro" as const : "general" as const })) };
}

// Todo lo que muestra la pantalla y puede cambiar: saldos, traspasos de hoy y la tasa del día.
export async function leerTodo(supabase: SupabaseClient): Promise<Lectura> {
  const [cajas, lista, tasa] = await Promise.all([
    cajasDeTraspaso(supabase),
    supabase.from("v_traspasos").select("operacion_id, dia, serie, numero, origen, destino, origen_nombre, destino_nombre, moneda_origen, moneda_destino, total, importe_destino, tc_real, referencia, glosa, anulado, created_at").eq("dia", hoyContable()).order("created_at", { ascending: false }).limit(50),
    tasaDelDia(supabase),
  ]);
  if ("mensaje" in cajas) return { ok: false, ...cajas };
  const falla = lista.error ?? tasa.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return { ok: true, cajas: cajas.cajas, lista: (lista.data ?? []) as Fila[], tasa: tasa.data as Tasa };
}
