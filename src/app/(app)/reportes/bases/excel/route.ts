import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { hoyIso } from "@/lib/fechas";
import { MAX_DIAS_INFORME } from "@/lib/informe-bases";
import { hojaDetalleBases, hojaResumenBases } from "@/lib/informe-bases-excel";
import { mensajeLibro } from "@/lib/libros";
import { LECTURA } from "@/lib/menu";
import { validarPeriodo } from "@/lib/reportes";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerInforme } from "../datos";

const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// Informe a las bases en .xlsx, con el resumen y el detalle. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para descargar el informe.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return texto("Tu rol no tiene acceso al informe.", 403);
  const q = request.nextUrl.searchParams;
  const p = validarPeriodo(q.get("desde") ?? "", q.get("hasta") ?? "", hoyIso(), MAX_DIAS_INFORME);
  if (!p.ok) return texto(p.mensaje, 400);

  const r = await leerInforme(await crearCliente(), p.desde, p.hasta, true);
  if (!r.ok) {
    if (r.codigo === "42501") return texto("Tu rol no tiene acceso al informe.", 403);
    const m = mensajeLibro(r);
    if (m.esperado) return texto(m.mensaje, r.codigo === "57014" ? 413 : 400);
    console.error(`informe a las bases: ${r.codigo ?? ""} ${r.mensaje}`);
    return texto("No se pudo generar el informe. Intenta de nuevo.", 500);
  }
  const hojas = [hojaResumenBases(r.datos, ctx.orgNombre), hojaDetalleBases(r.datos, ctx.orgNombre)];
  const buffer = await writeExcelFile(hojas.map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: h.horizontal ? "landscape" as const : undefined }))).toBuffer();
  return new Response(new Uint8Array(buffer), { headers: { "Content-Type": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "Content-Disposition": `attachment; filename="informe-bases_${p.desde}_${p.hasta}.xlsx"`, ...sinCache } });
}
