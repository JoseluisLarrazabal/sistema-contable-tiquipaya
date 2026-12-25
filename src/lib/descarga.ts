import type { SupabaseClient } from "@supabase/supabase-js";

const SIN_CACHE = { "Cache-Control": "no-store" };
export const respuestaTexto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...SIN_CACHE } });

// Entrega un .xlsx con datos del sindicato. Antes lo anota en la bitácora (SEG-02): si no se puede anotar, no se entrega. `detalle` dice de quién es, si es de una persona.
// `supabase` va recién creado: el plazo de cada cliente cuenta desde su primera consulta, y armar un libro grande puede agotarlo.
export async function entregarExcel(supabase: SupabaseClient, cuerpo: Buffer | ReadableStream, nombre: string, detalle?: string) {
  const { error } = await supabase.rpc("registrar_descarga", { p_archivo: nombre, p_detalle: detalle?.replace(/[\p{C}\u115F\u1160\u3164\uFFA0]/gu, "").trim().slice(0, 150) || null });
  if (error) {
    console.error(`registro de descarga: ${error.code} ${error.message}`);
    return respuestaTexto("No se pudo registrar la descarga, así que no se entregó el archivo. Intenta de nuevo.", 500);
  }
  return new Response(cuerpo instanceof ReadableStream ? cuerpo : new Uint8Array(cuerpo), {
    headers: { "Content-Type": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "Content-Disposition": `attachment; filename="${nombre}"`, ...SIN_CACHE },
  });
}
