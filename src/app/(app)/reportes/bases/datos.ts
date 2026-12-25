import type { SupabaseClient } from "@supabase/supabase-js";
import type { Informe } from "@/lib/informe-bases";

export type LecturaInforme = { ok: true; datos: Informe } | { ok: false; codigo?: string; mensaje: string };

// La página y el Excel leen aquí. tope: la pantalla lo pasa para no pintar de más; el Excel no.
export async function leerInforme(supabase: SupabaseClient, desde: string, hasta: string, detalle: boolean, tope?: number): Promise<LecturaInforme> {
  const r = await supabase.rpc("informe_bases", { p_desde: desde, p_hasta: hasta, p_detalle: detalle, p_tope: tope ?? null });
  return r.error ? { ok: false, codigo: r.error.code, mensaje: r.error.message } : { ok: true, datos: r.data as Informe };
}
