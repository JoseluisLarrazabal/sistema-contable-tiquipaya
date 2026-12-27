import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { ahoraEmision, textoEmision } from "@/lib/libros";
import { AJUSTE_ANCHO, hojaPlan } from "@/lib/libros-excel";
import type { PlanArbol } from "@/lib/plan-arbol";

// El plan vigente en .xlsx, con los mismos datos que la pantalla. La base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el plan.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso al plan de cuentas.", 403);
  const { data, error } = await (await crearCliente()).rpc("plan_arbol");
  if (error) {
    console.error(`plan excel: ${error.code} ${error.message}`);
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  const d = data as PlanArbol;
  if (!d.plan) return respuestaTexto("Todavía no hay un plan de cuentas activo.", 400);
  const h = hojaPlan(d, ctx.orgNombre, textoEmision(ahoraEmision(), ctx.nombre), request.nextUrl.searchParams.get("apagadas") === "1");
  const archivo = await writeExcelFile([{ sheet: h.nombre, data: h.filas, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" as const }], { features: [AJUSTE_ANCHO] }).toBuffer();
  return entregarExcel(await crearCliente(), archivo, `plan_de_cuentas_${d.hoy}.xlsx`);
}
