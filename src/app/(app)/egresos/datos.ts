import type { SupabaseClient } from "@supabase/supabase-js";
import type { Caja, Fila } from "./egresos";

type CajaDiaria = { codigo: string; nombre: string; tipo: string; moneda: string; saldo_final: number | string };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Saldos de las cajas y egresos de hoy: lo que cambia al registrar. Lo leen la página y la acción que refresca sin recargar la página.
// Los egresos salen de cajas de ingresos en bolivianos; la de ahorro tiene su propio registro y la de dólares no se ofrece en el MVP.
export async function leerSaldosYLista(supabase: SupabaseClient): Promise<{ ok: true; cajas: Caja[]; lista: Fila[] } | { ok: false; codigo?: string; mensaje: string }> {
  const [cajas, lista] = await Promise.all([
    supabase.rpc("caja_diaria"),
    supabase.from("v_egresos").select("operacion_id, serie, numero, beneficiario, concepto, total, anulado, created_at").eq("dia", hoyContable()).order("created_at", { ascending: false }).limit(50),
  ]);
  const falla = cajas.error ?? lista.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return {
    ok: true,
    cajas: (cajas.data as CajaDiaria[]).filter((c) => c.tipo === "ingresos" && c.moneda === "BOB").map((c) => ({ codigo: c.codigo, nombre: c.nombre, saldo: Number(c.saldo_final) })),
    lista: (lista.data ?? []) as Fila[],
  };
}
