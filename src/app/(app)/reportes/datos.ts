import type { SupabaseClient } from "@supabase/supabase-js";
import type { CajaReporte, ClaveReporte, Ingresos } from "@/lib/reportes";

export type Datos =
  | { clave: "ingresos-documento"; datos: Ingresos }
  | { clave: "resumen-ingresos"; datos: Ingresos }
  | { clave: "caja-ahorro"; datos: CajaReporte }
  | { clave: "caja-ingresos"; datos: CajaReporte };
export type Lectura = ({ ok: true } & Datos) | { ok: false; codigo?: string; mensaje: string };

// La página y la descarga de Excel leen aquí: la misma función de la base, así que pantalla, impresión y Excel no pueden discrepar.
// Quien llama ya validó el periodo; la base lo valida otra vez y exige el rol (CON o ADM).
export async function leerReporte(supabase: SupabaseClient, clave: ClaveReporte, desde: string, hasta: string): Promise<Lectura> {
  const args = { p_desde: desde, p_hasta: hasta };
  const r =
    clave === "ingresos-documento" ? await supabase.rpc("reporte_ingresos", args)
    : clave === "resumen-ingresos" ? await supabase.rpc("resumen_ingresos", args)
    : await supabase.rpc("reporte_caja", { p_tipo: clave === "caja-ahorro" ? "ahorro" : "ingresos", ...args });
  if (r.error) return { ok: false, codigo: r.error.code, mensaje: r.error.message };
  return { ok: true, clave, datos: r.data } as Lectura;
}
