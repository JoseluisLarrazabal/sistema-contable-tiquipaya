import type { SupabaseClient } from "@supabase/supabase-js";

// Las cajas generales asignadas a quien mira van primero, la habitual delante, para que sea la elegida por defecto. Si la lectura falla, queda el orden por código.
export async function propiaPrimero<T extends { codigo: string }>(supabase: SupabaseClient, cajas: T[]): Promise<T[]> {
  const uid = (await supabase.auth.getClaims()).data?.claims.sub;
  if (!uid || cajas.length < 2) return cajas;
  const { data } = await supabase.from("v_caja_usuarios").select("codigo,habitual").eq("user_id", uid).eq("tipo", "ingresos");
  const mias = new Map((data ?? []).map((x) => [x.codigo as string, x.habitual ? 2 : 1]));
  return [...cajas].sort((a, b) => (mias.get(b.codigo) ?? 0) - (mias.get(a.codigo) ?? 0));
}
