// Excel de los informes por periodo: mismas filas y cifras que la pantalla, con todas las líneas del periodo. Solo servidor.
import type { NextRequest } from "next/server";
import writeExcelFile, { type Row } from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "./descarga";
import { formatearFecha } from "./buscar";
import { hoyIso } from "./fechas";
import { leerFiltros, MAX_LINEAS_EXCEL, nombreDe, TIPOS, type Filtros, type Movimientos, type Tipo, type Ventas } from "./informes";
import { LECTURA } from "./menu";
import { fecha, FORMATO_BS, num, texto } from "./reportes-excel";
import { obtenerContexto } from "./sesion";
import { crearCliente } from "./supabase/server";

const cantidad = (n: number, negrita = false) => ({ value: Number(n), type: Number, format: "#,##0.####", align: "right" as const, ...(negrita && { fontWeight: "bold" as const }) });
const fuerte = (n: number) => num(n, FORMATO_BS, true);
const titulos = (nombres: string[]) => nombres.map((h) => texto(h, true));
const cabecera = (titulo: string, f: Filtros, filtros: (string | undefined)[]): Row[] => [
  [texto(titulo, true)],
  [texto([`Periodo: desde ${formatearFecha(f.desde)} al ${formatearFecha(f.hasta)}`, ...filtros].filter(Boolean).join(" · "))],
  [],
];

type Hoja = { nombre: string; filas: Row[]; anchos: number[] };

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

export function hojaMovimientos(tipo: Tipo, d: Movimientos, f: Filtros): Hoja {
  const t = TIPOS[tipo];
  const filas: Row[] = cabecera(t.titulo, f, [
    f.codigo && `Concepto: ${nombreDe(d.conceptos, f.codigo)}`, f.medio && `Medio: ${nombreDe(d.medios, f.medio)}`,
  ].map((x) => x || undefined));
  filas.push(titulos(["Fecha", "N.º", t.persona, "Placa", "Concepto", "Medio", "Cantidad", "Total Bs", "Total $us", "Observación"]));
  let grupo = "";
  for (const x of d.filas) {
    if (x.concepto !== grupo) {
      grupo = x.concepto;
      const g = d.grupos.find((y) => y.codigo === grupo)!;
      filas.push([texto(g.nombre, true), texto(""), texto(""), texto(""), texto(""), texto(""), cantidad(g.cantidad, true), fuerte(g.bs), fuerte(g.usd), texto("Total del concepto")]);
    }
    filas.push([fecha(x.fecha), texto(x.recibo), texto(x.persona), texto(x.placa), texto(nombreDe(d.conceptos, x.concepto)), texto(x.medio), cantidad(x.cantidad),
      num(x.moneda === "BOB" ? x.importe : null), num(x.moneda === "USD" ? x.importe : null), texto(x.anulado ? "Anulado (no suma)" : "")]);
  }
  filas.push([texto("Total general", true), texto(""), texto(""), texto(""), texto(""), texto(""), texto(""), fuerte(d.bs), fuerte(d.usd), texto("")]);
  return { nombre: t.volverA, filas, anchos: [12, 14, 34, 10, 30, 20, 10, 15, 15, 18] };
}

export function hojaVentas(d: Ventas, f: Filtros): Hoja {
  const filas: Row[] = cabecera("Ventas de materiales por periodo", f, [f.codigo ? `Artículo: ${nombreDe(d.articulos, f.codigo)}` : undefined]);
  filas.push(titulos(["Fecha", "N.º", "Comprador", "Artículo", "Cantidad", "Venta Bs", "Venta $us", "Costo Bs", "Diferencia Bs", "Observación"]));
  let grupo = "";
  for (const x of d.filas) {
    if (x.articulo !== grupo) {
      grupo = x.articulo;
      const g = d.grupos.find((y) => y.codigo === grupo)!;
      filas.push([texto(g.nombre, true), texto(""), texto(""), texto(""), cantidad(g.cantidad, true), fuerte(g.bs), fuerte(g.usd), fuerte(g.costo), fuerte(g.diferencia), texto("Total del artículo")]);
    }
    filas.push([fecha(x.fecha), texto(x.recibo), texto(x.persona), texto(nombreDe(d.articulos, x.articulo)), cantidad(x.cantidad),
      num(x.moneda === "BOB" ? x.venta : null), num(x.moneda === "USD" ? x.venta : null), num(x.costo), num(x.diferencia), texto(x.anulado ? "Anulado (no suma)" : "")]);
  }
  filas.push([texto("Total general", true), texto(""), texto(""), texto(""), cantidad(d.cantidad, true), fuerte(d.bs), fuerte(d.usd), fuerte(d.costo), fuerte(d.diferencia), texto("")]);
  return { nombre: "Ventas de materiales", filas, anchos: [12, 14, 34, 30, 10, 14, 14, 14, 14, 18] };
}

export const excelMovimientos = (request: NextRequest, tipo: Tipo) =>
  descargar(request, "concepto", TIPOS[tipo].archivo, "informe_movimientos",
    (f) => ({ p_tipo: tipo, p_desde: f.desde, p_hasta: f.hasta, p_concepto: f.codigo ?? null, p_caja: f.medio ?? null }), (d: Movimientos, f) => hojaMovimientos(tipo, d, f));

export const excelVentas = (request: NextRequest) =>
  descargar(request, "articulo", "ventas-materiales", "informe_ventas_materiales",
    (f) => ({ p_desde: f.desde, p_hasta: f.hasta, p_articulo: f.codigo ?? null }), hojaVentas);
