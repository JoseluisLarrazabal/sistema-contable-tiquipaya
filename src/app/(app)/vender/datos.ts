import type { SupabaseClient } from "@supabase/supabase-js";
import { aCentavos } from "@/lib/dinero";
import { leerCajas, type CajaCobro } from "@/lib/cajas-cobro";
import type { Rol } from "@/lib/menu";

export type Articulo = { codigo: string; nombre: string; precio: number; cantidad: number; unidad: string };
export type Venta = { operacion_id: string; recibo: string; comprador: string | null; total: number; anulado: boolean; hora: string };
// La reposición de material es el concepto 10016: precio en centavos (null: se escribe el importe), o por qué aquí no se cobra.
export type ConceptoReposicion = { precio: number | null } | { aviso: string };
export type Lectura = { articulos: Articulo[]; ventas: Venta[]; cajas: CajaCobro[] | null; reposicion: ConceptoReposicion };

type ConceptoV = { activo: boolean; naturaleza: string; importe_libre: boolean; roles_habilitados: string[]; precio_vigente: number | string | null; uso: string | null; requisito: string | null };

// La base decide al cobrar; esto solo evita ofrecer lo que se rechazaría y dice por qué.
function reposicion(c: ConceptoV | null, rol: Rol, precio: number | string | null | undefined): ConceptoReposicion {
  if (!c || !c.activo || !["ingreso_libre", "ingreso_restringido"].includes(c.naturaleza) || c.uso !== null || c.requisito !== null)
    return { aviso: "La reposición de material (concepto 10016) no está disponible. Avisa a Contabilidad." };
  if (!c.roles_habilitados.includes(rol))
    return { aviso: "Tu usuario no cobra «Reposición de material»: la cobra Contabilidad. Un motivo con precio fijo se cobra en «Otros ingresos»." };
  if (c.importe_libre) return { precio: null };
  return precio == null ? { aviso: "«Reposición de material» no tiene precio: pide a Contabilidad que lo ponga." } : { precio: aCentavos(Number(precio)) };
}

// fecha: la de un recibo del talonario de contingencia, con los precios de ese día (la existencia es la de ahora).
// Precios y existencias que se pueden vender, y las ventas de hoy (AUX ve las suyas). Sin costos: ninguna de las dos consultas los trae.
export async function leerVenta(supabase: SupabaseClient, rol: Rol, fecha?: string, cobro?: string): Promise<Lectura> {
  const [a, v, cajas, k] = await Promise.all([fecha ? supabase.rpc("contingencia_precios", { p_fecha: fecha }) : supabase.rpc("articulos_en_venta"), supabase.rpc("ventas_de_hoy"), leerCajas(supabase, cobro),
    supabase.from("v_conceptos").select("activo, naturaleza, importe_libre, roles_habilitados, precio_vigente, uso, requisito").eq("codigo", "10016").maybeSingle()]);
  const falla = a.error ?? v.error ?? k.error;
  if (falla) throw falla;
  return {
    cajas,
    reposicion: reposicion(k.data as ConceptoV | null, rol, fecha ? (a.data.conceptos as Record<string, number>)["10016"] : (k.data as ConceptoV | null)?.precio_vigente),
    articulos: ((fecha ? a.data.articulos : a.data) as (Omit<Articulo, "precio"> & { precio: number | string })[]).map((x) => ({ ...x, precio: aCentavos(Number(x.precio)) })),
    ventas: (v.data as (Omit<Venta, "total"> & { total: number | string })[]).map((x) => ({ ...x, total: aCentavos(Number(x.total)) })),
  };
}
