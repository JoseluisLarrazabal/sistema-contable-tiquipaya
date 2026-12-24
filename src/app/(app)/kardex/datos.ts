import type { SupabaseClient } from "@supabase/supabase-js";
import type { Canaston, Entrada, Kardex, ListaSemanas, SinRequisito } from "@/lib/kardex";

export type Datos =
  | { vista: "vehiculo"; datos: Kardex }
  | { vista: "semanas"; datos: ListaSemanas }
  | { vista: "canaston"; datos: Canaston }
  | { vista: "cuota"; datos: SinRequisito };
export type Lectura = ({ ok: true } & Datos) | { ok: false; codigo?: string; mensaje: string };

// La página y la descarga de Excel leen aquí: la misma función de la base, así que pantalla, impresión y Excel no pueden discrepar.
// La base exige el rol (CON o ADM) y vuelve a validar gestión, línea y corte. La vista «vehiculo» se llama solo con un vehículo elegido.
export async function leerKardex(supabase: SupabaseClient, e: Entrada): Promise<Lectura> {
  const p_gestion = e.gestion ?? null;
  const r =
    e.vista === "vehiculo" ? await supabase.rpc("kardex_vehiculo", { p_vehiculo: e.vehiculo, p_gestion })
    : e.vista === "semanas" ? await supabase.rpc("semanas_sin_comprar", { p_gestion, p_linea: e.linea ?? null, p_modalidad: e.modalidad ?? null })
    : e.vista === "cuota" ? await supabase.rpc("socios_sin_requisito", { p_requisito: e.requisito, p_gestion })
    : await supabase.rpc("elegibilidad_canaston", { p_gestion, p_corte: e.corte ?? null, p_linea: e.linea ?? null });
  if (r.error) return { ok: false, codigo: r.error.code, mensaje: r.error.message };
  return { ok: true, vista: e.vista, datos: r.data } as Lectura;
}
