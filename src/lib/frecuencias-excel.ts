// «Falta pagar» en Excel, con las mismas filas y el mismo resumen que la pantalla y la impresión. Textos como String: nada se ejecuta como fórmula.
import type { Row } from "write-excel-file/node";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { formatearFecha, formatearPlaca } from "./buscar.ts";
import { cuantasDebe, filtrarVehiculos, FILTROS, porFiltro, textoDebe, textoPago, totales, type Filtro, type ReporteFrecuencias, type Vista } from "./frecuencias.ts";

// «3 vehículos · 12 semanas sin pagar»: lo dicen la pantalla y el Excel.
export function resumenLista(t: ReturnType<typeof totales>, filtro: Filtro): string {
  const n = (x: number, uno: string, varios: string) => `${x} ${x === 1 ? uno : varios}`;
  return [
    n(t.vehiculos, "vehículo", "vehículos"),
    ...(filtro !== "pagaron" ? [`${n(t.semanas, "semana", "semanas")} sin pagar`, ...(t.anios ? [`${n(t.anios, "año", "años")} de volqueta sin pagar`] : [])] : []),
    ...(filtro !== "deben" ? [n(t.pagadas, "semana pagada", "semanas pagadas"), ...(t.aniosPagados ? [`${n(t.aniosPagados, "año pagado", "años pagados")} de volqueta`] : [])] : []),
  ].join(" · ");
}

// Lo que se debe va por el lunes de la semana y lo pagado por la fecha del cobro: lo dicen la impresión y el Excel.
export function textoPeriodo(filtro: Filtro, d: { desde: string; hasta: string }): string {
  const que = { deben: "Semanas por su lunes", pagaron: "Cobros", todos: "Deudas por el lunes de la semana y pagos por la fecha del cobro" }[filtro];
  return `${que}, del ${formatearFecha(d.desde)} al ${formatearFecha(d.hasta)}`;
}

export function hojaPendientes(d: ReporteFrecuencias, vista: Vista, filtro: Filtro, org: string, busqueda: string, aviso: string | null): HojaExcel {
  const hojas = vista === "hojas";
  const ve = { debe: filtro !== "pagaron", pago: filtro !== "deben" };
  const vistas = filtrarVehiculos(porFiltro(d.vehiculos, filtro), busqueda);
  const encabezado = ["Placa", "Móvil", hojas ? "Categoría" : "Código", "Titular", ...(ve.debe ? ["Debe", "Semanas que debe"] : []), ...(ve.pago ? ["Semanas pagadas", "Recibo", "Cobrado el"] : [])];
  const filas: Row[] = [[texto(FILTROS[filtro].titulo[vista], true)], [texto(org)],
    [texto(`${textoPeriodo(filtro, d)}${busqueda ? ` · Búsqueda: «${busqueda}»` : ""}`)],
    ...(aviso ? [[texto(aviso)]] : []), [], encabezado.map((h) => texto(h, true))];
  for (const v of vistas) {
    const quien = [texto(v.placa ? formatearPlaca(v.placa) : "Sin placa"), texto(v.movil), texto(hojas ? v.linea : v.codigo), texto(v.titular)];
    // Un renglón por recibo, para que cada fecha de cobro sea una fecha; lo que debe va solo en el primero.
    const pagos = ve.pago && v.pagadas.length ? v.pagadas : [null];
    pagos.forEach((p, i) => filas.push([...quien,
      ...(ve.debe ? (i === 0 ? [num(cuantasDebe(v) || null, "0"), texto(textoDebe(v.debe, d.gestion, v.revisar, v.nivelar))] : [texto(""), texto("")]) : []),
      ...(ve.pago ? (p ? [texto(textoPago(p, d.gestion)), texto(p.recibo), fecha(p.fecha)] : [texto(""), texto(""), texto("")]) : [])]));
  }
  filas.push([], [texto(`Total: ${resumenLista(totales(vistas), filtro)}`, true)]);
  return { nombre: hojas ? "Hojas de ruta" : "Frecuencias", filas, anchos: [12, 8, hojas ? 18 : 10, 30, ...(ve.debe ? [8, 40] : []), ...(ve.pago ? [28, 16, 12] : [])], horizontal: true };
}
