import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { hojasConciliacion } from "@/lib/conciliacion-banco";
import { escribe } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { UUID } from "@/lib/socios-entrada";
import { leerCerrada } from "../../datos";

// Una conciliación cerrada en .xlsx, con su extracto. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(_: NextRequest, { params }: RouteContext<"/contabilidad/conciliacion-banco/[id]/excel">) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar la conciliación.", 401);
  if (ctx.tipo === "sin_acceso" || !escribe(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a la conciliación bancaria.", 403);
  const { id } = await params;
  const r = UUID.test(id) ? await leerCerrada(id) : null;
  if (!r || ("error" in r && r.code === "P0002")) return respuestaTexto("Esa conciliación no existe.", 404);
  if ("error" in r) return respuestaTexto(r.error, 500);
  const buffer = await writeExcelFile(hojasConciliacion(r.datos, ctx.orgNombre)
    .map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), stickyRowsCount: h.fijas }))).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `conciliacion-bancaria_${r.datos.corte}_v${r.datos.version}.xlsx`);
}
