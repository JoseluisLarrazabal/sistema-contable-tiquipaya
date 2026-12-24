import type { SupabaseClient } from "@supabase/supabase-js";

// La caja de ingresos asignada a quien mira va primero, para que sea la elegida por defecto. Si la lectura falla, queda el orden por código.
export async function propiaPrimero<T extends { codigo: string }>(supabase: SupabaseClient, cajas: T[]): Promise<T[]> {
  const uid = (await supabase.auth.getClaims()).data?.claims.sub;
  if (!uid || cajas.length < 2) return cajas;
  const { data } = await supabase.from("v_caja_usuarios").select("codigo").eq("user_id", uid).eq("tipo", "ingresos");
  const mias = new Set((data ?? []).map((x) => x.codigo as string));
  return [...cajas].sort((a, b) => Number(mias.has(b.codigo)) - Number(mias.has(a.codigo)));
}
