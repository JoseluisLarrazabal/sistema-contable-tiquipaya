import { Readable } from "node:stream";
import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerEntrada, mensajeLibro } from "@/lib/libros";
import { hojaDatosDiario, hojaDiario, hojaMayor, hojaSumas } from "@/lib/libros-excel";
import { hoyIso } from "@/lib/fechas";
import { leerDiarioEntero, leerLibro } from "../datos";

const XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
// 20 mil asientos ocupan 0,8 GB de memoria al armar el libro (60 mil, 1,9 GB): más que un trimestre lleno. Pasado eso se baja por partes.
const MAX_ASIENTOS = 20_000;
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
  const supabase = await crearCliente();
  // Los fondos van siempre detallados en el Excel: agruparlos es solo una forma de ver la pantalla.
  const pedido = { ...e, desde, hasta, pagina: undefined, agrupar: false };
  const lectura = e.libro === "diario" ? await leerDiarioEntero(supabase, pedido, MAX_ASIENTOS) : await leerLibro(supabase, pedido);
  if (lectura === "grande") return texto(`Este periodo pasa de ${MAX_ASIENTOS.toLocaleString("es-BO")} asientos. Descárgalo por trimestre o por mes.`, 413);
  if (lectura === null) return texto("Se registraron asientos mientras se preparaba el archivo. Descárgalo de nuevo.", 409);
  if (!lectura.ok) {
    if (lectura.codigo === "42501") return texto("Tu rol no tiene acceso a los libros.", 403);
    if (lectura.codigo === "57014") return texto(mensajeLibro(lectura).mensaje, 413);
    if (lectura.codigo === "P0001" || lectura.codigo === "P0002") return texto(lectura.mensaje, 400);
    console.error(`libro ${e.libro}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
    return texto("No se pudo generar el libro. Intenta de nuevo.", 500);
  }
  const org = ctx.orgNombre;
  const hojas = lectura.libro === "diario" ? [hojaDiario(lectura.datos, org, e), hojaDatosDiario(lectura.datos)] : [lectura.libro === "mayor" ? hojaMayor(lectura.datos, org) : hojaSumas(lectura.datos, org)];
  // Por partes: Vercel no entrega más de 4,5 MB de una vez y un trimestre lleno pasa de eso.
  const archivo = await writeExcelFile(hojas.map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" as const, stickyRowsCount: h.fijas }))).toStream();
  const cuenta = lectura.libro === "mayor" ? `_${lectura.datos.cuenta.codigo}` : "";
  const nombre = `${e.libro}${cuenta}_${desde}${desde === hasta ? "" : `_${hasta}`}.xlsx`;
  return new Response(Readable.toWeb(archivo as Readable) as ReadableStream, { headers: { "Content-Type": XLSX, "Content-Disposition": `attachment; filename="${nombre}"`, ...sinCache } });
}
