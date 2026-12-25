import { Readable } from "node:stream";
import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerEntrada, MAX_ASIENTOS_EXCEL, mensajeLibro, nombreVehiculo } from "@/lib/libros";
import { hojaDatosDiario, hojaDiario, hojaMayor, hojaSubcuentas, hojaSumas } from "@/lib/libros-excel";
import { hoyIso } from "@/lib/fechas";
import { leerDiarioEntero, leerLibro } from "../datos";

// Descarga de un libro en .xlsx. Mismo control que la página: sesión, rol de lectura y periodo válido; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el libro.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a los libros.", 403);

  const e = leerEntrada(Object.fromEntries(request.nextUrl.searchParams), hoyIso());
  if (!e.periodo.ok) return respuestaTexto(e.periodo.mensaje, 400);
  if (e.errores.length) return respuestaTexto(e.errores[0], 400);
  if ((e.libro === "mayor" || e.libro === "subcuentas") && !e.cuenta) return respuestaTexto("Elige la cuenta.", 400);

  const { desde, hasta } = e.periodo;
  const supabase = await crearCliente();
  // Los fondos van siempre detallados en el Excel: agruparlos es solo una forma de ver la pantalla.
  const pedido = { ...e, desde, hasta, pagina: undefined, agrupar: false };
  const lectura = e.libro === "diario" ? await leerDiarioEntero(supabase, pedido, MAX_ASIENTOS_EXCEL) : await leerLibro(supabase, pedido);
  if (lectura === "grande") return respuestaTexto(`Este periodo pasa de ${MAX_ASIENTOS_EXCEL.toLocaleString("es-BO")} asientos. Descárgalo por trimestre o por mes.`, 413);
  if (lectura === null) return respuestaTexto("Se registraron asientos mientras se preparaba el archivo. Descárgalo de nuevo.", 409);
  if (!lectura.ok) {
    if (lectura.codigo === "42501") return respuestaTexto("Tu rol no tiene acceso a los libros.", 403);
    if (lectura.codigo === "57014") return respuestaTexto(mensajeLibro(lectura).mensaje, 413);
    if (lectura.codigo === "P0001" || lectura.codigo === "P0002") return respuestaTexto(lectura.mensaje, 400);
    console.error(`libro ${e.libro}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
    return respuestaTexto("No se pudo generar el libro. Intenta de nuevo.", 500);
  }
  const org = ctx.orgNombre;
  const hojas = lectura.libro === "diario" ? [hojaDiario(lectura.datos, org, e), hojaDatosDiario(lectura.datos)] : [lectura.libro === "mayor" ? hojaMayor(lectura.datos, org) : lectura.libro === "subcuentas" ? hojaSubcuentas(lectura.datos, org) : hojaSumas(lectura.datos, org)];
  // Por partes: Vercel no entrega más de 4,5 MB de una vez y un trimestre lleno pasa de eso.
  const archivo = await writeExcelFile(hojas.map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" as const, stickyRowsCount: h.fijas }))).toStream();
  const cuenta = lectura.libro === "mayor" || lectura.libro === "subcuentas" ? `_${lectura.datos.cuenta.codigo}` : "";
  const nombre = `${e.libro}${cuenta}_${desde}${desde === hasta ? "" : `_${hasta}`}.xlsx`;
  return entregarExcel(await crearCliente(), Readable.toWeb(archivo as Readable) as ReadableStream, nombre,
    lectura.libro === "mayor" ? [lectura.datos.persona?.nombre, lectura.datos.vehiculo && nombreVehiculo(lectura.datos.vehiculo)].filter(Boolean).join(" · ") : undefined);
}
