import type { SupabaseClient } from "@supabase/supabase-js";
import type { Rol } from "@/lib/menu";
import { propiaPrimero } from "@/lib/caja-propia";
import type { Caja, Concepto, Fila, Fondo } from "./egresos";

type ConceptoV = { codigo: string; nombre: string; fondo: string | null; roles_habilitados: string[]; serie: string };
type FondoV = { codigo: string; nombre: string; vigente_desde: string; vigente_hasta: string | null };
type CajaDiaria = { codigo: string; nombre: string; tipo: string; moneda: string; saldo_final: number | string };

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

export type Lectura = { ok: true; cajas: Caja[]; lista: Fila[]; conceptos: Concepto[]; fondos: Fondo[] } | { ok: false; codigo?: string; mensaje: string };

// Todo lo que muestra la pantalla y puede cambiar: saldos, egresos de hoy, conceptos y fondos. La lee la página y la acción que relee sin recargar.
// Los egresos salen de cajas de ingresos en bolivianos y, solo para Contabilidad, del banco general (cheque o transferencia). El ahorro tiene su propio registro y los dólares no se ofrecen.
export async function leerTodo(supabase: SupabaseClient, rol: Rol): Promise<Lectura> {
  const hoy = hoyContable();
  const [cajas, bancos, lista, conceptos, fondos] = await Promise.all([
    supabase.rpc("caja_diaria"),
    supabase.from("v_cajas_catalogo").select("codigo").eq("tipo", "banco").eq("uso", "general"),
    supabase.from("v_egresos").select("operacion_id, serie, numero, beneficiario, concepto, total, moneda, anulado, created_at").eq("dia", hoy).order("created_at", { ascending: false }).limit(50),
    supabase.from("v_conceptos").select("codigo, nombre, fondo, roles_habilitados, serie").eq("naturaleza", "egreso").eq("activo", true).is("uso", null).order("nombre"),
    supabase.from("v_centros_costo").select("codigo, nombre, vigente_desde, vigente_hasta").order("codigo"),
  ]);
  const falla = cajas.error ?? bancos.error ?? lista.error ?? conceptos.error ?? fondos.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  const pagan = new Set(rol === "CON" ? (bancos.data ?? []).map((b) => b.codigo as string) : []);
  return {
    ok: true,
    cajas: await propiaPrimero(supabase, (cajas.data as CajaDiaria[]).filter((c) => (c.tipo === "ingresos" || pagan.has(c.codigo)) && c.moneda === "BOB")
      .map((c) => ({ codigo: c.codigo, nombre: c.nombre, saldo: Number(c.saldo_final), banco: c.tipo === "banco" }))),
    lista: (lista.data ?? []) as Fila[],
    conceptos: (conceptos.data as ConceptoV[]).filter((c) => c.serie === "EG" && c.roles_habilitados.includes(rol)).map((c) => ({ codigo: c.codigo, nombre: c.nombre, fondo: c.fondo })),
    fondos: (fondos.data as FondoV[]).filter((f) => f.vigente_desde <= hoy && (f.vigente_hasta === null || f.vigente_hasta >= hoy)).map((f) => ({ codigo: f.codigo, nombre: f.nombre })),
  };
}
