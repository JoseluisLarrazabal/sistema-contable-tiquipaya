import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { hojasEeff } from "@/lib/eeff-excel";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { UUID } from "@/lib/socios-entrada";
import { leerEmitido } from "../datos";

// Los estados emitidos en .xlsx. Mismo control que la página: solo Administración; la base vuelve a exigir el rol.
export async function GET(_: NextRequest, { params }: RouteContext<"/contabilidad/gestion/emitido/[id]/excel">) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar los estados financieros.", 401);
  if (ctx.tipo === "sin_acceso" || ctx.rol !== "ADM") return respuestaTexto("Tu rol no tiene acceso a los estados financieros emitidos.", 403);
  const { id } = await params;
  const e = UUID.test(id) ? await leerEmitido(id) : null;
  if (!e) return respuestaTexto("Esos estados financieros no existen o todavía no se emitieron.", 404);
  const buffer = await writeExcelFile(hojasEeff(e).map((h) => ({ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })) }))).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `estados-financieros_${e.gestion}_v${e.numero}.xlsx`);
}
