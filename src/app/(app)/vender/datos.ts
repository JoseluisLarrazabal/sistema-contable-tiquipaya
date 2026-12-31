import type { SupabaseClient } from "@supabase/supabase-js";
import { aCentavos } from "@/lib/dinero";
import { leerCajas, type CajaCobro } from "@/lib/cajas-cobro";

export type Articulo = { codigo: string; nombre: string; precio: number; cantidad: number; unidad: string; tipo: string | null };
export type Venta = { operacion_id: string; recibo: string; comprador: string | null; total: number; anulado: boolean; hora: string };
export type Lectura = { articulos: Articulo[]; ventas: Venta[]; cajas: CajaCobro[] | null };

// fecha: la de un recibo del talonario de contingencia, con los precios de ese día (la existencia es la de ahora).
// Precios y existencias que se pueden vender, y las ventas de hoy (AUX ve las suyas). Sin costos: ninguna de las dos consultas los trae.
export async function leerVenta(supabase: SupabaseClient, fecha?: string, cobro?: string): Promise<Lectura> {
  const [a, v, cajas] = await Promise.all([fecha ? supabase.rpc("contingencia_precios", { p_fecha: fecha }) : supabase.rpc("articulos_en_venta"), supabase.rpc("ventas_de_hoy"), leerCajas(supabase, cobro, !fecha)]);
  const falla = a.error ?? v.error;
  if (falla) throw falla;
  return {
    cajas,
    articulos: ((fecha ? a.data.articulos : a.data) as (Omit<Articulo, "precio"> & { precio: number | string })[]).map((x) => ({ ...x, precio: aCentavos(Number(x.precio)) })),
    ventas: (v.data as (Omit<Venta, "total"> & { total: number | string })[]).map((x) => ({ ...x, total: aCentavos(Number(x.total)) })),
  };
}
