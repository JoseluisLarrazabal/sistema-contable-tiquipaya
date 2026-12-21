import type { SupabaseClient } from "@supabase/supabase-js";
import type { CajaTraspaso, Moneda } from "@/lib/tesoreria-entrada";

export type CajaSaldo = CajaTraspaso & { saldo: number };
export type Tasa = { fecha: string; valor: number | null; ultima: { fecha: string; valor: number } | null };
export type Fila = {
  operacion_id: string; serie: string; numero: number; origen_nombre: string; destino_nombre: string; moneda_origen: Moneda; moneda_destino: Moneda;
  total: number | string; importe_destino: number | string; tc_real: number | string | null; referencia: string | null; glosa: string | null; anulado: boolean; created_at: string;
};
export type Lectura = { ok: true; cajas: CajaSaldo[]; lista: Fila[]; tasa: Tasa } | { ok: false; codigo?: string; mensaje: string };
type CajaDiaria = { codigo: string; nombre: string; tipo: string; moneda: Moneda; saldo_final: number | string };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Las cajas entre las que se puede traspasar: efectivo de ingresos y bancos, en cualquier moneda. La de ahorro es dinero de terceros y no se ofrece.
export async function cajasDeTraspaso(supabase: SupabaseClient): Promise<{ cajas: CajaSaldo[] } | { codigo?: string; mensaje: string }> {
  const r = await supabase.rpc("caja_diaria");
  if (r.error) return { codigo: r.error.code, mensaje: r.error.message };
  return { cajas: (r.data as CajaDiaria[]).filter((c) => c.tipo !== "ahorro").map((c) => ({ codigo: c.codigo, nombre: c.nombre, tipo: c.tipo, moneda: c.moneda, saldo: Number(c.saldo_final) })) };
}

// Todo lo que muestra la pantalla y puede cambiar: saldos, traspasos de hoy y la tasa del día.
export async function leerTodo(supabase: SupabaseClient): Promise<Lectura> {
  const [cajas, lista, tasa] = await Promise.all([
    cajasDeTraspaso(supabase),
    supabase.from("v_traspasos").select("operacion_id, serie, numero, origen_nombre, destino_nombre, moneda_origen, moneda_destino, total, importe_destino, tc_real, referencia, glosa, anulado, created_at").eq("dia", hoyContable()).order("created_at", { ascending: false }).limit(50),
    supabase.rpc("tipo_cambio_del_dia"),
  ]);
  if ("mensaje" in cajas) return { ok: false, ...cajas };
  const falla = lista.error ?? tasa.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return { ok: true, cajas: cajas.cajas, lista: (lista.data ?? []) as Fila[], tasa: tasa.data as Tasa };
}
