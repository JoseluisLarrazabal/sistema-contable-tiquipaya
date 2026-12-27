import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { ESCRIBE } from "@/lib/menu";
import { hojaPlanilla } from "@/lib/planilla";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerPlanilla } from "../../datos";

// La planilla en .xlsx. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(_: NextRequest, { params }: RouteContext<"/contabilidad/planillas/[id]/excel">) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar la planilla.", 401);
  if (ctx.tipo === "sin_acceso" || !ESCRIBE.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a las planillas.", 403);
  const p = await leerPlanilla((await params).id);
  if (!p) return respuestaTexto("La planilla no existe.", 404);
  const h = hojaPlanilla(p, p.lineas.map((l) => l.resultado), ctx.orgNombre);
  const buffer = await writeExcelFile([{ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" as const, stickyRowsCount: h.fijas }]).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `${p.clase === "mensual" ? `planilla_${p.mes.slice(0, 7)}` : `aguinaldos_${p.mes.slice(0, 4)}`}.xlsx`);
}
