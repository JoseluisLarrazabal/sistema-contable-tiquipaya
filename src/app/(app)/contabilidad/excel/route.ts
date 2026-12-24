import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerEntrada, mensajeLibro } from "@/lib/libros";
import { hojaDiario, hojaMayor, hojaSumas } from "@/lib/libros-excel";
import { hoyIso } from "@/lib/fechas";
import { leerLibro } from "../datos";

const XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// Descarga de un libro en .xlsx. Mismo control que la página: sesión, rol de lectura y periodo válido; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para descargar el libro.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return texto("Tu rol no tiene acceso a los libros.", 403);

  const e = leerEntrada(Object.fromEntries(request.nextUrl.searchParams), hoyIso());
  if (!e.periodo.ok) return texto(e.periodo.mensaje, 400);
  if (e.errores.length) return texto(e.errores[0], 400);
  if (e.libro === "mayor" && !e.cuenta) return texto("Elige la cuenta del libro mayor.", 400);

  const { desde, hasta } = e.periodo;
  const lectura = await leerLibro(await crearCliente(), { libro: e.libro, desde, hasta, cuenta: e.cuenta, fondo: e.fondo, persona: e.persona, nivel: e.nivel, detalle: e.detalle });
  if (!lectura.ok) {
    if (lectura.codigo === "42501") return texto("Tu rol no tiene acceso a los libros.", 403);
    if (lectura.codigo === "57014") return texto(mensajeLibro(lectura).mensaje, 413);
    if (lectura.codigo === "P0001" || lectura.codigo === "P0002") return texto(lectura.mensaje, 400);
    console.error(`libro ${e.libro}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
    return texto("No se pudo generar el libro. Intenta de nuevo.", 500);
  }
  const hoja = lectura.libro === "diario" ? hojaDiario(lectura.datos, ctx.orgNombre) : lectura.libro === "mayor" ? hojaMayor(lectura.datos, ctx.orgNombre) : hojaSumas(lectura.datos, ctx.orgNombre);
  const buffer = await writeExcelFile(hoja.filas, { sheet: hoja.nombre, columns: hoja.anchos.map((width) => ({ width })), orientation: "landscape" as const }).toBuffer();
  const cuenta = lectura.libro === "mayor" ? `_${lectura.datos.cuenta.codigo}` : "";
  const nombre = `${e.libro}${cuenta}_${desde}${desde === hasta ? "" : `_${hasta}`}.xlsx`;
  return new Response(new Uint8Array(buffer), { headers: { "Content-Type": XLSX, "Content-Disposition": `attachment; filename="${nombre}"`, ...sinCache } });
}
