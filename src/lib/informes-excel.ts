// Excel de los informes por periodo: mismas filas y cifras que la pantalla, con todas las líneas del periodo. Solo servidor.
import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "./descarga";
import { hoyIso } from "./fechas";
import { leerFiltros, MAX_LINEAS_EXCEL, TIPOS, type Filtros, type Movimientos, type Tipo } from "./informes";
import { hojaCompras, hojaMovimientos, hojaVentas, type Hoja } from "./informes-hojas";
import { LECTURA } from "./menu";
import { obtenerContexto } from "./sesion";
import { crearCliente } from "./supabase/server";

async function descargar(request: NextRequest, clave: "concepto" | "articulo", archivo: string, funcion: string, args: (f: Filtros) => object, hoja: (d: never, f: Filtros) => Hoja) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el reporte.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a este reporte.", 403);

  const e = leerFiltros((k) => request.nextUrl.searchParams.get(k), hoyIso(), clave);
  if (!e.ok) return respuestaTexto(e.mensaje, 400);
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc(funcion, { ...args(e), p_pagina: 1, p_por_pagina: MAX_LINEAS_EXCEL });
  if (error) {
    if (error.code === "42501") return respuestaTexto("Tu rol no tiene acceso a este reporte.", 403);
    console.error(`${funcion}: ${error.code ?? ""} ${error.message}`);
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  if ((data as { lineas: number }).lineas > MAX_LINEAS_EXCEL) return respuestaTexto(`Este periodo pasa de ${MAX_LINEAS_EXCEL.toLocaleString("es-BO")} líneas. Descárgalo por meses.`, 413);
  const h = hoja(data as never, e);
  const buffer = await writeExcelFile(h.filas, { sheet: h.nombre, columns: h.anchos.map((width) => ({ width })), orientation: "landscape" }).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `${archivo}_${e.desde}_${e.hasta}.xlsx`);
}

export const excelMovimientos = (request: NextRequest, tipo: Tipo) =>
  descargar(request, "concepto", TIPOS[tipo].archivo, "informe_movimientos",
    (f) => ({ p_tipo: tipo, p_desde: f.desde, p_hasta: f.hasta, p_concepto: f.codigo ?? null, p_caja: f.medio ?? null }), (d: Movimientos, f) => hojaMovimientos(tipo, d, f));

export const excelVentas = (request: NextRequest) =>
  descargar(request, "articulo", "ventas-materiales", "informe_ventas_materiales",
    (f) => ({ p_desde: f.desde, p_hasta: f.hasta, p_articulo: f.codigo ?? null }), hojaVentas);

export const excelCompras = (request: NextRequest) =>
  descargar(request, "articulo", "compras-materiales", "informe_compras_materiales",
    (f) => ({ p_desde: f.desde, p_hasta: f.hasta, p_articulo: f.codigo ?? null }), hojaCompras);
