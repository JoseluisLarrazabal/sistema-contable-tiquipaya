import { crearCliente } from "@/lib/supabase/server";
import { tasaDelDia } from "@/lib/tasa";

// Lo que la barra superior vuelve a leer al cambiar de pantalla: la tasa que rige hoy (tasaDelDia la registra si falta; si no pudo, la última) y las cajas sin arqueo. La base exige el rol en cada una;
// lo que falla llega como null y la barra se muestra sin ello. «Hoy» lo decide la base, nunca el reloj del navegador.
export async function GET() {
  const supabase = await crearCliente();
  const [tasa, cajas] = await Promise.all([tasaDelDia(supabase), supabase.rpc("cajas_sin_arqueo")]);
  for (const e of [tasa.error, cajas.error]) {
    if (e && e.code !== "42501") console.error(`barra: ${e.code ?? ""} ${e.message}`); // 42501: su rol no cuenta cajas
  }
  const dia = tasa.data as { fecha: string; valor: number | null; de?: string } | null; // null: no se pudo leer; de: la que rige es de ese día
  return Response.json({ tasa: dia && { fecha: dia.de ?? dia.fecha, valor: dia.valor, heredada: !!dia.de }, cajas: cajas.data ?? null }, { headers: { "cache-control": "no-store" } });
}
