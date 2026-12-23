import type { SupabaseClient } from "@supabase/supabase-js";
import type { Rol } from "@/lib/menu";
import { aCentavos } from "@/lib/dinero";
import { esRequisitoPago } from "@/lib/conceptos";
import type { Concepto, Fila, Fondo } from "./ingresos";

type ConceptoV = {
  codigo: string; nombre: string; naturaleza: string; serie: string; fondo: string | null; exige_persona: boolean; importe_libre: boolean;
  roles_habilitados: string[]; precio_vigente: number | string | null; uso: string | null; requisito: string | null;
};
type FondoV = { codigo: string; nombre: string; vigente_desde: string; vigente_hasta: string | null };
type FilaV = Omit<Fila, "total"> & { total: number | string };

// Solo para filtrar los fondos vigentes; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// Las mismas naturalezas que admite registrar_ingreso: la base decide, esto solo evita ofrecer lo que se rechazaría.
const NATURALEZAS = ["ingreso_libre", "ingreso_restringido", "pasivo_tercero", "garantia", "aporte_patrimonial"];
const SERIES_AJENAS = ["HR", "AH", "EG", "AS"];

export type Lectura = { ok: true; lista: Fila[]; conceptos: Concepto[]; fondos: Fondo[] } | { ok: false; codigo?: string; mensaje: string };

// Todo lo que muestra la pantalla y puede cambiar: lo cobrado hoy, el catálogo (con su precio de hoy) y los fondos. La lee la página y la acción que relee sin recargar.
export async function leerTodo(supabase: SupabaseClient, rol: Rol): Promise<Lectura> {
  const hoy = hoyContable();
  const [lista, conceptos, fondos] = await Promise.all([
    supabase.rpc("ingresos_de_hoy"),
    supabase.from("v_conceptos").select("codigo, nombre, naturaleza, serie, fondo, exige_persona, importe_libre, roles_habilitados, precio_vigente, uso, requisito").eq("activo", true).order("nombre"),
    supabase.from("v_centros_costo").select("codigo, nombre, vigente_desde, vigente_hasta").order("codigo"),
  ]);
  const falla = lista.error ?? conceptos.error ?? fondos.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return {
    ok: true,
    lista: ((lista.data ?? []) as FilaV[]).map((r) => ({ ...r, total: Number(r.total) })),
    conceptos: (conceptos.data as ConceptoV[])
      .filter((c) => NATURALEZAS.includes(c.naturaleza) && c.uso === null && !SERIES_AJENAS.includes(c.serie) && c.roles_habilitados.includes(rol) && (c.importe_libre || c.precio_vigente !== null))
      .map((c) => ({ codigo: c.codigo, nombre: c.nombre, fondo: c.fondo, libre: c.importe_libre, precio: c.importe_libre ? null : aCentavos(Number(c.precio_vigente)), exigePersona: c.exige_persona,
        requisito: esRequisitoPago(c.requisito) ? c.requisito : null })),
    fondos: (fondos.data as FondoV[]).filter((f) => f.vigente_desde <= hoy && (f.vigente_hasta === null || f.vigente_hasta >= hoy)).map((f) => ({ codigo: f.codigo, nombre: f.nombre })),
  };
}
