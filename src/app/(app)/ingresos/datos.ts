import type { SupabaseClient } from "@supabase/supabase-js";
import type { Rol } from "@/lib/menu";
import { aCentavos } from "@/lib/dinero";
import type { Requisito } from "@/lib/conceptos";
import { leerCajas, type CajaCobro } from "@/lib/cajas-cobro";
import { REPOSICION } from "@/lib/ingresos-entrada";
import { tasaDelDia } from "@/lib/tasa";
import type { Tasa } from "../ahorros/datos";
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

export type Lectura = { ok: true; lista: Fila[]; conceptos: Concepto[]; fondos: Fondo[]; tasa: Tasa; cajas: CajaCobro[] | null } | { ok: false; codigo?: string; mensaje: string };

// fecha: la de un recibo del talonario de contingencia, con los precios y fondos de ese día.
// Todo lo que muestra la pantalla y puede cambiar: lo cobrado hoy, el catálogo (con su precio de hoy) y los fondos. La lee la página y la acción que relee sin recargar.
export async function leerTodo(supabase: SupabaseClient, rol: Rol, fecha?: string, cobro?: string): Promise<Lectura> {
  const hoy = fecha ?? hoyContable();
  const [lista, conceptos, fondos, tasa, deEseDia, cajas] = await Promise.all([
    supabase.rpc("ingresos_de_hoy"),
    supabase.from("v_conceptos").select("codigo, nombre, naturaleza, serie, fondo, exige_persona, importe_libre, roles_habilitados, precio_vigente, uso, requisito").eq("activo", true).order("nombre"),
    supabase.from("v_centros_costo").select("codigo, nombre, vigente_desde, vigente_hasta").order("codigo"),
    tasaDelDia(supabase, fecha), // para cobrar en dólares
    fecha ? supabase.rpc("contingencia_precios", { p_fecha: fecha }) : null,
    leerCajas(supabase, cobro, !fecha), // si falla no cuenta como lectura fallida: se cobra en la habitual. Con el talonario, sin bancos
  ]);
  const falla = lista.error ?? conceptos.error ?? fondos.error ?? tasa.error ?? deEseDia?.error;
  if (falla) return { ok: false, codigo: falla.code, mensaje: falla.message };
  return {
    ok: true,
    cajas,
    tasa: tasa.data as Tasa,
    lista: ((lista.data ?? []) as FilaV[]).map((r) => ({ ...r, total: Number(r.total) })),
    conceptos: (conceptos.data as ConceptoV[])
      .map((c) => (deEseDia ? { ...c, precio_vigente: (deEseDia.data.conceptos as Record<string, number>)[c.codigo] ?? null, fondo: (deEseDia.data.fondos as Record<string, string>)[c.codigo] ?? null } : c))
      .filter((c) => NATURALEZAS.includes(c.naturaleza) && c.uso === null && !SERIES_AJENAS.includes(c.serie) && c.roles_habilitados.includes(rol)
        && (c.importe_libre ? rol !== "AUX" || c.codigo === REPOSICION : c.precio_vigente !== null)) // de importe libre, la auxiliar solo cobra la reposición de material
      .map((c) => ({ codigo: c.codigo, nombre: c.nombre, fondo: c.fondo, libre: c.importe_libre, precio: c.importe_libre ? null : aCentavos(Number(c.precio_vigente)), exigePersona: c.exige_persona,
        requisito: c.requisito as Requisito | null })),
    fondos: (fondos.data as FondoV[]).filter((f) => f.vigente_desde <= hoy && (f.vigente_hasta === null || f.vigente_hasta >= hoy)).map((f) => ({ codigo: f.codigo, nombre: f.nombre })),
  };
}
