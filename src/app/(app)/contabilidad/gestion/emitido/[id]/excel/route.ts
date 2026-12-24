import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { hojasEeff } from "@/lib/eeff-excel";
import { obtenerContexto } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { leerEmitido } from "../datos";

const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// Los estados emitidos en .xlsx. Mismo control que la página: solo Administración; la base vuelve a exigir el rol.
export async function GET(_: NextRequest, { params }: RouteContext<"/contabilidad/gestion/emitido/[id]/excel">) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para descargar los estados financieros.", 401);
  if (ctx.tipo === "sin_acceso" || ctx.rol !== "ADM") return texto("Tu rol no tiene acceso a los estados financieros emitidos.", 403);
  const { id } = await params;
  const e = UUID.test(id) ? await leerEmitido(id) : null;
  if (!e) return texto("Esos estados financieros no existen o todavía no se emitieron.", 404);
  const buffer = await writeExcelFile(hojasEeff(e).map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })) }))).toBuffer();
  return new Response(new Uint8Array(buffer), { headers: {
    "Content-Type": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "Content-Disposition": `attachment; filename="estados-financieros_${e.gestion}_v${e.numero}.xlsx"`, ...sinCache } });
}
