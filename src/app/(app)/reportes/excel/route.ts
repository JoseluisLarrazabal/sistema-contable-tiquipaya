import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { esClave, leerFiltro, REPORTES, textoCajas, validarPeriodo } from "@/lib/reportes";
import { hojaArqueo, hojaCaja, hojaIngresos, hojaNivelaciones } from "@/lib/reportes-excel";
import { hoyIso } from "@/lib/fechas";
import { cajasDelReporte, leerReporte } from "../datos";

// Descarga de un reporte en .xlsx. Mismo control que la página: sesión, rol de lectura y periodo válido; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el reporte.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a los reportes.", 403);

  const q = request.nextUrl.searchParams;
  const clave = q.get("r") ?? undefined;
  if (!esClave(clave)) return respuestaTexto("Reporte desconocido.", 400);
  const p = validarPeriodo(q.get("desde") ?? undefined, q.get("hasta") ?? undefined, hoyIso(), REPORTES[clave].maxDias);
  if (!p.ok) return respuestaTexto(p.mensaje, 400);

  const supabase = await crearCliente();
  const pedidas = q.getAll("caja").filter(Boolean);
  const disponibles = await cajasDelReporte(supabase, clave);
  if (pedidas.some((x) => !disponibles.some((c) => c.codigo === x))) return respuestaTexto("Caja desconocida.", 400);
  const marcadas = disponibles.filter((c) => pedidas.includes(c.codigo));
  const elegidas = clave === "arqueo" ? (marcadas.length > 0 ? marcadas : disponibles).slice(0, 1) : marcadas.length === 1 ? marcadas : [];
  const cabeceraCaja = textoCajas(elegidas, disponibles.length, disponibles.some((c) => c.tipo === "banco"));
  const lectura = await leerReporte(supabase, clave, p.desde, p.hasta, elegidas.map((c) => c.codigo));
  if (!lectura.ok) {
    if (lectura.codigo === "42501") return respuestaTexto("Tu rol no tiene acceso a los reportes.", 403);
    if (lectura.codigo === "P0001") return respuestaTexto("El periodo no es válido.", 400);
    console.error(`reporte ${clave}: ${lectura.codigo ?? ""} ${lectura.mensaje}`);
    return respuestaTexto("No se pudo generar el reporte. Intenta de nuevo.", 500);
  }
  const hoja = lectura.clave === "ingresos-documento" || lectura.clave === "resumen-ingresos" ? hojaIngresos(lectura.clave, lectura.datos, cabeceraCaja)
    : lectura.clave === "nivelaciones" ? hojaNivelaciones(lectura.datos)
    : lectura.clave === "arqueo" ? hojaArqueo(lectura.datos, `Caja: ${elegidas[0].nombre} (${elegidas[0].codigo})`)
    : hojaCaja(lectura.clave, lectura.datos, cabeceraCaja, leerFiltro(q.get("mostrar"), q.get("operacion"), q.get("q")));
  const buffer = await writeExcelFile(hoja.filas, { sheet: hoja.nombre, columns: hoja.anchos.map((width) => ({ width })), ...(hoja.horizontal && { orientation: "landscape" as const }) }).toBuffer();
  const nombre = `${clave}_${p.desde}${p.desde === p.hasta ? "" : `_${p.hasta}`}.xlsx`;
  return entregarExcel(await crearCliente(), buffer, nombre);
}
