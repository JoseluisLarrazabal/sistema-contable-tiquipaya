import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { ESCRIBE } from "@/lib/menu";
import { hojaPlanilla } from "@/lib/planilla";
import { obtenerContexto } from "@/lib/sesion";
import { leerPlanilla } from "../../datos";

const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// La planilla en .xlsx. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(_: NextRequest, { params }: RouteContext<"/contabilidad/planillas/[id]/excel">) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para descargar la planilla.", 401);
  if (ctx.tipo === "sin_acceso" || !ESCRIBE.includes(ctx.rol)) return texto("Tu rol no tiene acceso a las planillas.", 403);
  const p = await leerPlanilla((await params).id);
  if (!p) return texto("La planilla no existe.", 404);
  const h = hojaPlanilla(p, p.lineas.map((l) => l.resultado), ctx.orgNombre);
  const buffer = await writeExcelFile([{ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" as const, stickyRowsCount: h.fijas }]).toBuffer();
  return new Response(new Uint8Array(buffer), { headers: { "Content-Type": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "Content-Disposition": `attachment; filename="${p.clase === "mensual" ? `planilla_${p.mes.slice(0, 7)}` : `aguinaldos_${p.mes.slice(0, 4)}`}.xlsx"`, ...sinCache } });
}
