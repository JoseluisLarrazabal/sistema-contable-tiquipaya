// Filas de la hoja de Excel de cada reporte, con la misma disposición y las mismas cifras que la impresión.
// Importes como números (centavos enteros → dos decimales exactos) y fechas como fechas. Los textos van siempre como String:
// nunca se pide type "Formula", así que una celda que empieza con «=» queda como texto y no se ejecuta.
import type { Row } from "write-excel-file/node";
import { aCentavos } from "./dinero.ts";
import { formatearFecha } from "./buscar.ts";
import { etiquetaNivelacion, notaGestion, NOTA_NIVELACIONES, REPORTES, mostrarUsd, sumarCajas, textoSemanas, variasCajas, type CajaReporte, type ClaveReporte, type Ingresos, type Nivelaciones } from "./reportes.ts";

export const FORMATO_BS = "#,##0.00";
const FORMATO_FECHA = "dd/mm/yyyy";
const FORMATO_CANT = "#,##0.####";

export const texto = (value: string | null | undefined, negrita = false) => ({ value: value ?? "", type: String, ...(negrita && { fontWeight: "bold" as const }) });
export const num = (n: number | null | undefined, format = FORMATO_BS, negrita = false) =>
  n == null ? { value: "", type: String } : { value: aCentavos(n) / 100, type: Number, format, align: "right" as const, ...(negrita && { fontWeight: "bold" as const }) };
const cantidad = (n: number, negrita = false) => ({ value: Math.round(n * 10_000) / 10_000, type: Number, format: FORMATO_CANT, align: "right" as const, ...(negrita && { fontWeight: "bold" as const }) });
export const fecha = (iso: string) => ({ value: new Date(Date.UTC(Number(iso.slice(0, 4)), Number(iso.slice(5, 7)) - 1, Number(iso.slice(8, 10)))), type: Date, format: FORMATO_FECHA, align: "left" as const });

// fijas: cuántas filas de arriba quedan a la vista al bajar.
export type HojaExcel = { nombre: string; filas: Row[]; anchos: number[]; horizontal: boolean; fijas?: number };

function cabecera(clave: ClaveReporte, desde: string, hasta: string, vacias: number, caja?: string): Row[] {
  const r = REPORTES[clave];
  const rell = Array.from({ length: vacias }, () => texto(""));
  return [[texto(r.titulo, true), ...rell], [texto(`Periodo: desde ${formatearFecha(desde)} al ${formatearFecha(hasta)}${caja ? ` · ${caja}` : ""}`), ...rell], []];
}

export function hojaIngresos(clave: "ingresos-documento" | "resumen-ingresos", d: Ingresos, caja?: string): HojaExcel {
  const detalle = clave === "ingresos-documento";
  const filas: Row[] = cabecera(clave, d.desde, d.hasta, 0, caja);
  if (detalle) {
    filas.push(["Fecha", "Documento", "Cliente / concepto", "Código", "Cant.", "Total Bs", "Total $us", "Observación"].map((h) => texto(h, true)));
    for (const g of d.grupos) {
      filas.push([texto(g.nombre, true)]);
      for (const c of g.conceptos) {
        filas.push([texto(""), texto(""), texto(c.nombre, true), texto(c.codigo, true), cantidad(c.cantidad, true), num(c.bs, FORMATO_BS, true), num(c.usd, FORMATO_BS, true), texto("")]);
        for (const x of c.documentos ?? []) {
          filas.push([fecha(x.fecha), texto(x.recibo), texto(x.cliente), texto(c.codigo), cantidad(x.cantidad), num(x.bs), num(x.usd),
            texto([notaGestion(x), x.anulado ? "Anulado" : x.anula ? `Anula ${x.anula}` : ""].filter(Boolean).join(" · "))]);
        }
      }
      filas.push([texto(""), texto(""), texto(`Subtotal ${g.nombre}`, true), texto(""), cantidad(g.cantidad, true), num(g.bs, FORMATO_BS, true), num(g.usd, FORMATO_BS, true), texto("")]);
    }
    filas.push([texto(""), texto(""), texto("Total general", true), texto(""), cantidad(d.total.cantidad, true), num(d.total.bs, FORMATO_BS, true), num(d.total.usd, FORMATO_BS, true), texto("")]);
    return { nombre: "Ingresos por documento", filas, anchos: [12, 14, 38, 12, 9, 15, 15, 24], horizontal: false };
  }
  filas.push(["Código", "Nombre", "Cant.", "Total Bs", "Total $us"].map((h) => texto(h, true)));
  for (const g of d.grupos) {
    filas.push([texto(g.nombre, true)]);
    for (const c of g.conceptos) filas.push([texto(c.codigo), texto(c.nombre), cantidad(c.cantidad), num(c.bs), num(c.usd)]);
    filas.push([texto(""), texto(`Subtotal ${g.nombre}`, true), cantidad(g.cantidad, true), num(g.bs, FORMATO_BS, true), num(g.usd, FORMATO_BS, true)]);
  }
  filas.push([texto(""), texto("Total general", true), cantidad(d.total.cantidad, true), num(d.total.bs, FORMATO_BS, true), num(d.total.usd, FORMATO_BS, true)]);
  return { nombre: "Resumen de ingresos", filas, anchos: [12, 40, 9, 15, 15], horizontal: false };
}

export function hojaCaja(clave: "caja-ahorro" | "caja-ingresos", d: CajaReporte, caja?: string): HojaExcel {
  const usd = mostrarUsd(d);
  const varias = variasCajas(d);
  const filas: Row[] = cabecera(clave, d.desde, d.hasta, 0, caja);
  const monedas = d.cajas.filter((c) => usd || c.moneda === "BOB");
  for (const c of monedas) filas.push([texto(`Saldo inicial ${c.nombre}`, true), num(c.saldo_inicial, FORMATO_BS, true)]);
  filas.push([]);
  const col = (m: "BOB" | "USD", v: number | null) => (v == null ? null : m === "BOB" ? [num(v), texto("")] : [texto(""), num(v)]);
  const enc = ["Fecha", "Hora", "Operación", "Cliente", "Detalle", "N.º recibo", "Ingreso Bs", ...(usd ? ["Ingreso $us"] : []), "Egreso Bs", ...(usd ? ["Egreso $us"] : []), "Observación", ...(varias ? ["Caja"] : [])];
  filas.push(enc.map((h) => texto(h, true)));
  for (const m of d.movimientos) {
    const ing = col(m.moneda, m.ingreso) ?? [texto(""), texto("")];
    const egr = col(m.moneda, m.egreso) ?? [texto(""), texto("")];
    filas.push([fecha(m.fecha), texto(m.hora), texto(m.operacion), texto(m.cliente), texto(m.detalle), texto(m.recibo),
      ing[0], ...(usd ? [ing[1]] : []), egr[0], ...(usd ? [egr[1]] : []), texto(m.anulado ? "Anulado" : m.anula ? `Anula ${m.anula}` : ""), ...(varias ? [texto(m.caja)] : [])]);
  }
  filas.push([]);
  filas.push(["Caja", "Moneda", "Saldo inicial", "Ingresos", "Egresos", "Anulaciones de días anteriores", "Neto", "Saldo final"].map((h) => ({ ...texto(h, true), wrap: true })));
  for (const c of monedas) {
    filas.push([texto(c.nombre), texto(c.moneda === "USD" ? "$us" : "Bs"), num(c.saldo_inicial), num(c.ingresos), num(c.egresos), num(c.anulaciones_previas), num(c.neto), num(c.saldo_final, FORMATO_BS, true)]);
  }
  for (const m of ["BOB", "USD"] as const) {
    const de = monedas.filter((c) => c.moneda === m);
    if (de.length < 2) continue;
    const t = sumarCajas(de)!;
    filas.push([texto("Total (sin las entregas entre cajas)", true), texto(m === "USD" ? "$us" : "Bs"), ...[t.saldo_inicial, t.ingresos, t.egresos, t.anulaciones_previas, t.neto, t.saldo_final].map((v) => num(v, FORMATO_BS, true))]);
  }
  return { nombre: clave === "caja-ahorro" ? "Caja de ahorro" : "Ingresos y egresos", filas,
    anchos: [12, 8, 26, 26, 30, 14, 15, ...(usd ? [15] : []), 15, ...(usd ? [15] : []), 24, ...(varias ? [10] : [])], horizontal: true };
}

export function hojaNivelaciones(d: Nivelaciones): HojaExcel {
  const filas: Row[] = cabecera("nivelaciones", d.desde, d.hasta, 0);
  filas.push(["Fecha", "Recibo", "Placa", "Titular", "Concepto", "Gestión", "Semanas", "Cuáles", "Total Bs", "Total $us", "Observación"].map((h) => texto(h, true)));
  for (const x of d.filas) {
    filas.push([fecha(x.fecha), texto(x.recibo), texto(x.placa), texto(x.titular), texto(x.concepto), texto(x.gestiones.join(", ")), cantidad(x.cantidad), texto(textoSemanas(x.semanas)),
      num(x.bs), num(x.usd), texto(x.anulado ? "Anulado" : x.anula ? `Anula ${x.anula}` : "")]);
  }
  for (const x of d.resumen ?? []) {
    filas.push([texto(""), texto(""), texto(""), texto(etiquetaNivelacion(x)), texto(""), texto(""), cantidad(x.cantidad), texto(""), num(x.bs), num(x.usd), texto("")]);
  }
  filas.push([texto(""), texto(""), texto(""), texto("Total", true), texto(""), texto(""), cantidad(d.total.cantidad, true), texto(""), num(d.total.bs, FORMATO_BS, true), num(d.total.usd, FORMATO_BS, true), texto("")]);
  filas.push([texto(NOTA_NIVELACIONES)]);
  return { nombre: "Nivelaciones", filas, anchos: [12, 14, 11, 30, 24, 16, 9, 22, 15, 15, 18], horizontal: true };
}
