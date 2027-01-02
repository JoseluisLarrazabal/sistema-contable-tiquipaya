import { Readable } from "node:stream";
import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { mensajeDeError } from "@/lib/errores";
import { formatearBs, aCentavos } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { argumentos, leerFiltros, textoFiltros, TIPOS, VISTAS, type Asientos, type Consulta, type Resumen } from "@/lib/historial";
import { LECTURA } from "@/lib/menu";
import { fecha, num, texto } from "@/lib/reportes-excel";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

// shortcut: el libro se arma en memoria; si hiciera falta bajar más de una vez, escribirlo por partes.
// Un asiento ocupa unas cinco filas.
const TOPE = { movimientos: 20_000, asientos: 10_000 };
const POR_CONSULTA = 5000;
const bs = (n: number) => formatearBs(aCentavos(n));

type Fallo = { code: string; message: string };

// Lo mismo que se está viendo (cobros y pagos, resumen o asientos). Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el historial.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso al historial anterior.", 403);
  const { filtros: f, errores } = leerFiltros(Object.fromEntries(request.nextUrl.searchParams));
  if (errores.length) return respuestaTexto(errores.join(" "), 400);
  const fallo = (e: Fallo) => {
    if (e.code === "P0001") return respuestaTexto(mensajeDeError(e).mensaje, 400);
    console.error(`historial anterior excel: ${e.code} ${e.message}`);
    return respuestaTexto("No se pudo generar el archivo. Acorta las fechas o intenta de nuevo.", 500);
  };
  // Un cliente por consulta: el plazo de cada uno cuenta desde la primera, y todas juntas lo agotarían.
  const pedir = async (fn: string, args: object) => (await crearCliente()).rpc(fn, args);

  let columnas: [string, number][];
  let filas: ReturnType<typeof texto | typeof num | typeof fecha>[][] = [];
  let resumen: string[];
  if (f.v === "resumen") {
    const r = await pedir("anterior_resumen", argumentos(f));
    if (r.error) return fallo(r.error);
    columnas = [["Año", 7], ["Tipo", 22], ["Concepto", 50], ["Líneas", 9], ["Importe (Bs)", 15]];
    filas = (r.data as Resumen).map((x) => [num(x.anio, "0"), texto(TIPOS[x.tipo]), texto(x.concepto), num(x.lineas, "#,##0"), num(x.importe)]);
    resumen = ["Sin lo anulado."];
  } else {
    // Cobros y asientos se piden por páginas hasta el tope.
    const asientos = f.v === "asientos";
    const datos: (Consulta["filas"][number] | Asientos["filas"][number])[] = [];
    let primera: Consulta | Asientos | undefined;
    for (let pagina = 1; datos.length < TOPE[asientos ? "asientos" : "movimientos"]; pagina++) {
      const paginado = { p_pagina: pagina, p_limite: POR_CONSULTA };
      const r = await pedir(asientos ? "anterior_asientos" : "anterior_consultar", asientos
        ? { p_desde: f.desde ?? null, p_hasta: f.hasta ?? null, p_texto: f.q ?? null, ...paginado }
        : { ...argumentos(f), p_anulados: !!f.anulados, ...paginado });
      if (r.error) return fallo(r.error);
      const d = r.data as Consulta | Asientos;
      primera ??= d;
      datos.push(...d.filas);
      if (d.filas.length < POR_CONSULTA) break;
    }
    const total = primera!.total;
    const cuantas = datos.length < total
      ? `Trae ${asientos ? "los" : "las"} ${datos.length.toLocaleString("es-BO")} más recientes de ${total.toLocaleString("es-BO")}. Acorta las fechas para descargar lo demás.`
      : `${total.toLocaleString("es-BO")} ${asientos ? (total === 1 ? "asiento" : "asientos") : (total === 1 ? "línea" : "líneas")}.`;
    if (asientos) {
      const t = primera as Asientos;
      columnas = [["Fecha", 11], ["Base", 6], ["Tipo", 12], ["Número", 10], ["Glosa del asiento", 45], ["Cuenta", 14], ["Nombre de la cuenta", 34], ["Glosa de la línea", 40], ["Debe (Bs)", 14], ["Haber (Bs)", 14]];
      filas = (datos as Asientos["filas"]).flatMap((a) => (a.lineas.length ? a.lineas : [{ cuenta: null, nombre: null, glosa: null, debe: a.debe, haber: a.haber }])
        .map((l) => [fecha(a.fecha), num(a.base, "0"), texto(a.tipo), texto(a.numero), texto(a.glosa), texto(l.cuenta), texto(l.nombre), texto(l.glosa), num(l.debe), num(l.haber)]));
      resumen = [cuantas, `De todo lo filtrado: Debe ${bs(t.debe)} · Haber ${bs(t.haber)}`];
    } else {
      const t = primera as Consulta;
      columnas = [["Fecha", 11], ["Base", 6], ["Tipo", 20], ["Serie", 7], ["Número", 11], ["Anulado", 9], ["Nombre", 34], ["Placa", 11], ["Código", 9], ["Concepto", 40], ["Detalle", 40],
        ["Gestión", 8], ["Cantidad", 9], ["Importe (Bs)", 14], ["Medio", 11]];
      filas = (datos as Consulta["filas"]).map((x) => [fecha(x.fecha), num(x.base, "0"), texto(TIPOS[x.tipo]), texto(x.serie), texto(x.numero), texto(x.anulado ? "Anulado" : ""), texto(x.nombre),
        texto(x.placa), texto(x.codigo), texto(x.concepto), texto(x.detalle), num(x.gestion, "0"), num(x.cantidad, "#,##0.##"), num(x.importe), texto(x.medio)]);
      resumen = [cuantas, `De todo lo filtrado, sin lo anulado: Ingresos ${bs(t.ingresos)} · Egresos ${bs(t.egresos)} · Devolución de ahorro ${bs(t.devoluciones)}`];
    }
  }

  const hoja = [[texto(`Historial anterior (2022-2026): ${VISTAS[f.v]}`, true)], [texto(ctx.orgNombre)], [texto(textoFiltros(f))],
    ...resumen.map((t) => [texto(t)]), [texto("Del sistema anterior, solo de consulta: no entra en los libros.")], [],
    columnas.map(([h]) => texto(h, true)), ...filas];
  // En flujo: Vercel corta en 4,5 MB una respuesta entera.
  const archivo = await writeExcelFile(hoja, { sheet: "Historial", columns: columnas.map(([, width]) => ({ width })), orientation: "landscape" as const,
    stickyRowsCount: hoja.length - filas.length }).toStream();
  return entregarExcel(await crearCliente(), Readable.toWeb(archivo as Readable) as ReadableStream, `historial_anterior_${f.v}_${hoyIso()}.xlsx`, textoFiltros(f));
}
