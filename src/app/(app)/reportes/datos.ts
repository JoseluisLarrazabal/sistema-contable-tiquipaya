import type { SupabaseClient } from "@supabase/supabase-js";
import { soloCaja, type CajaReporte, type ClaveReporte, type Ingresos, type Nivelaciones } from "@/lib/reportes";

export type Datos =
  | { clave: "ingresos-documento"; datos: Ingresos }
  | { clave: "resumen-ingresos"; datos: Ingresos }
  | { clave: "caja-ahorro"; datos: CajaReporte }
  | { clave: "caja-ingresos"; datos: CajaReporte }
  | { clave: "nivelaciones"; datos: Nivelaciones };
export type Lectura = ({ ok: true } & Datos) | { ok: false; codigo?: string; mensaje: string };

export type CajaFiltro = { codigo: string; nombre: string };

// Lo que puede separar un reporte: las cajas de ahorro en el de ahorro; las de ingresos en los demás, y en los de ingresos también los bancos.
export async function cajasDelReporte(supabase: SupabaseClient, clave: ClaveReporte): Promise<CajaFiltro[]> {
  if (clave === "nivelaciones") return []; // no se separa por caja
  const r = await supabase.from("v_cajas_catalogo").select("codigo, nombre").in("tipo", clave === "caja-ahorro" ? ["ahorro"] : clave === "caja-ingresos" ? ["ingresos"] : ["ingresos", "banco"]).order("codigo");
  return (r.data ?? []) as CajaFiltro[];
}

// La página y la descarga de Excel leen aquí: la misma función de la base, así que pantalla, impresión y Excel no pueden discrepar.
// Quien llama ya validó el periodo; la base lo valida otra vez y exige el rol (CON o ADM).
export async function leerReporte(supabase: SupabaseClient, clave: ClaveReporte, desde: string, hasta: string, caja?: string): Promise<Lectura> {
  const args = { p_desde: desde, p_hasta: hasta };
  const ingresos = { ...args, ...(caja && { p_caja: caja }) };
  const r =
    clave === "ingresos-documento" ? await supabase.rpc("reporte_ingresos", ingresos)
    : clave === "resumen-ingresos" ? await supabase.rpc("resumen_ingresos", ingresos)
    : clave === "nivelaciones" ? await supabase.rpc("reporte_nivelaciones", args)
    : await supabase.rpc("reporte_caja", { p_tipo: clave === "caja-ahorro" ? "ahorro" : "ingresos", ...args });
  if (r.error) return { ok: false, codigo: r.error.code, mensaje: r.error.message };
  const porCaja = caja && (clave === "caja-ahorro" || clave === "caja-ingresos");
  return { ok: true, clave, datos: porCaja ? soloCaja(r.data as CajaReporte, caja) : r.data } as Lectura;
}
