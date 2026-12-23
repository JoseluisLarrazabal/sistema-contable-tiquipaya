import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerEntrada } from "@/lib/kardex";
import { hojaCanaston, hojaKardex, hojaSemanas } from "@/lib/kardex-excel";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { hoyIso } from "@/lib/fechas";
import { lineas } from "../../socios/datos";
import { leerKardex } from "../datos";

const XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// Descarga en .xlsx de la vista que se está viendo. Mismo control que la página: sesión y rol de lectura; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para descargar el kardex.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return texto("Tu rol no tiene acceso al kardex.", 403);

  const e = leerEntrada(Object.fromEntries(request.nextUrl.searchParams), hoyIso());
  if (e.errores.length) return texto(e.errores[0], 400);
  if (e.vista === "vehiculo" && !e.vehiculo) return texto("Elige el vehículo.", 400);
  if (e.vista === "cuota") return texto("Esta lista no tiene descarga en Excel.", 400);

  const lectura = await leerKardex(await crearCliente(), e);
  if (!lectura.ok) {
    if (lectura.codigo === "42501") return texto("Tu rol no tiene acceso al kardex.", 403);
    if (lectura.codigo === "P0001" || lectura.codigo === "P0002") return texto(lectura.mensaje, 400);
    console.error(`kardex ${e.vista}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
    return texto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  let hoja;
  if (lectura.vista === "vehiculo") hoja = hojaKardex(lectura.datos, ctx.orgNombre);
  else if (lectura.vista === "cuota") return texto("Esta lista no tiene descarga en Excel.", 400);
  else {
    const linea = e.linea ? (await lineas()).find((l) => l.id === e.linea)?.nombre : undefined;
    const filtros = linea ? `Línea ${linea}` : "Todas las líneas";
    hoja = lectura.vista === "semanas"
      ? hojaSemanas(lectura.datos, ctx.orgNombre, `${filtros} · ${e.modalidad ? ETIQUETA_MODALIDAD[e.modalidad] : "Todas las modalidades"}`)
      : hojaCanaston(lectura.datos, ctx.orgNombre, filtros);
  }
  const buffer = await writeExcelFile(hoja.filas, { sheet: hoja.nombre, columns: hoja.anchos.map((width) => ({ width })), orientation: "landscape" as const }).toBuffer();
  const sufijo = lectura.vista === "vehiculo" ? `_${lectura.datos.vehiculo.codigo}` : "";
  const nombre = `kardex-${e.vista}${sufijo}_${lectura.datos.gestion}.xlsx`.replace(/[^A-Za-z0-9._-]/g, "-");
  return new Response(new Uint8Array(buffer), { headers: { "Content-Type": XLSX, "Content-Disposition": `attachment; filename="${nombre}"`, ...sinCache } });
}
