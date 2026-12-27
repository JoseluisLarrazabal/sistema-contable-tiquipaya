import type { SupabaseClient } from "@supabase/supabase-js";

export type EstadoMes = "abierto" | "en_revision" | "cerrado";
export type Mes = { id: string; fecha_inicio: string; fecha_fin: string; estado: EstadoMes; pendientes: number; sin_cerrar_antes: number; sin_cerrar_desde: string | null; planillas: string[] };
export type Cierre = { hoy: string; anio: number; anios: number[]; periodos: Mes[] };

export async function leerCierre(supabase: SupabaseClient, anio: number | null): Promise<Cierre> {
  const { data, error } = await supabase.rpc("periodos_cierre", { p_anio: anio });
  if (error) throw new Error(error.message);
  return data as Cierre;
}
