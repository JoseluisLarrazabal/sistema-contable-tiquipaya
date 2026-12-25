import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { hojaActivos } from "@/lib/activos";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerReporte } from "../../datos";

// El reporte de activos en .xlsx. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(req: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el reporte.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a los activos fijos.", 403);
  const fecha = req.nextUrl.searchParams.get("fecha") ?? "";
  if (!fechaReal(fecha) || fecha > hoyIso()) return respuestaTexto("La fecha no es válida.", 400);
  const r = await leerReporte(fecha);
  if ("error" in r) return respuestaTexto(r.error, 500);
  const h = hojaActivos(r.datos, ctx.orgNombre);
  const buffer = await writeExcelFile([{ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" as const }]).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `activos-fijos_${fecha}.xlsx`);
}
