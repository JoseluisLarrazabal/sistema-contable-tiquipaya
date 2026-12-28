import { crearCliente } from "@/lib/supabase/server";

// Lo que la barra superior vuelve a leer al cambiar de pantalla: la tasa de hoy y las cajas sin arqueo. La base exige el rol en cada una;
// lo que falla llega como null y la barra se muestra sin ello. «Hoy» lo decide la base, nunca el reloj del navegador.
export async function GET() {
  const supabase = await crearCliente();
  const [tasa, cajas] = await Promise.all([supabase.rpc("tipo_cambio_del_dia"), supabase.rpc("cajas_sin_arqueo")]);
  for (const e of [tasa.error, cajas.error]) {
    if (e && e.code !== "42501") console.error(`barra: ${e.code ?? ""} ${e.message}`); // 42501: su rol no cuenta cajas
  }
  return Response.json({ tasa: tasa.data ?? null, cajas: cajas.data ?? null }, { headers: { "cache-control": "no-store" } });
}
