import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { hoyIso } from "@/lib/fechas";
import { MAX_DIAS_INFORME } from "@/lib/informe-bases";
import { hojaDetalleBases, hojaResumenBases } from "@/lib/informe-bases-excel";
import { mensajeLibro } from "@/lib/libros";
import { LECTURA } from "@/lib/menu";
import { validarPeriodo } from "@/lib/reportes";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerInforme } from "../datos";

// Informe a las bases en .xlsx, con el resumen y el detalle. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el informe.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso al informe.", 403);
  const q = request.nextUrl.searchParams;
  const p = validarPeriodo(q.get("desde") ?? "", q.get("hasta") ?? "", hoyIso(), MAX_DIAS_INFORME);
  if (!p.ok) return respuestaTexto(p.mensaje, 400);

  const supabase = await crearCliente();
  const r = await leerInforme(supabase, p.desde, p.hasta, true);
  if (!r.ok) {
    if (r.codigo === "42501") return respuestaTexto("Tu rol no tiene acceso al informe.", 403);
    const m = mensajeLibro(r);
    if (m.esperado) return respuestaTexto(m.mensaje, r.codigo === "57014" ? 413 : 400);
    console.error(`informe a las bases: ${r.codigo ?? ""} ${r.mensaje}`);
    return respuestaTexto("No se pudo generar el informe. Intenta de nuevo.", 500);
  }
  const hojas = [hojaResumenBases(r.datos, ctx.orgNombre), hojaDetalleBases(r.datos, ctx.orgNombre)];
  const buffer = await writeExcelFile(hojas.map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: h.horizontal ? "landscape" as const : undefined }))).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `informe-bases_${p.desde}_${p.hasta}.xlsx`);
}
