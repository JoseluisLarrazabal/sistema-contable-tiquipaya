// Filas del Excel de los informes por periodo: las mismas cifras que la pantalla. Puras, para poder probarlas.
// En una línea anulada las columnas de cifras van vacías (quien sume la columna no la cuenta): el importe va escrito en Observación.
import type { Row } from "write-excel-file/node";
import { formatearFecha } from "./buscar.ts";
import { FORMAS, nombreDe, TIPOS, type Compras, type Filtros, type Movimientos, type Tipo, type Ventas } from "./informes.ts";
import { fecha, FORMATO_BS, num, texto } from "./reportes-excel.ts";
import { dinero } from "./reportes.ts";

const cantidad = (n: number, negrita = false) => ({ value: Number(n), type: Number, format: "#,##0.####", align: "right" as const, ...(negrita && { fontWeight: "bold" as const }) });
const fuerte = (n: number) => num(n, FORMATO_BS, true);
const titulos = (nombres: string[]) => nombres.map((h) => texto(h, true));
type Marcada = { anulado: boolean; anula: string | null; moneda: "BOB" | "USD" };
const observacion = (x: Marcada, importe: number) =>
  texto(x.anulado ? `Anulado, no suma: ${x.moneda === "BOB" ? "Bs" : "$us"} ${dinero(importe)}` : x.anula ? `Anula ${x.anula}` : "");
const cabecera = (titulo: string, f: Filtros, filtros: (string | undefined)[]): Row[] => [
  [texto(titulo, true)],
  [texto([`Periodo: desde ${formatearFecha(f.desde)} al ${formatearFecha(f.hasta)}`, ...filtros].filter(Boolean).join(" · "))],
  [],
];

export type Hoja = { nombre: string; filas: Row[]; anchos: number[] };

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
    const suma = (moneda: "BOB" | "USD") => num(!x.anulado && x.moneda === moneda ? x.importe : null);
    filas.push([fecha(x.fecha), texto(x.recibo), texto(x.persona), texto(x.placa), texto(nombreDe(d.conceptos, x.concepto)), texto(x.medio), x.anulado ? texto("") : cantidad(x.cantidad),
      suma("BOB"), suma("USD"), observacion(x, x.importe)]);
  }
  filas.push([texto("Total general", true), texto(""), texto(""), texto(""), texto(""), texto(""), texto(""), fuerte(d.bs), fuerte(d.usd), texto("")]);
  return { nombre: t.volverA, filas, anchos: [12, 14, 34, 10, 30, 20, 10, 15, 15, 30] };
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
    const suma = (n: number | null) => num(x.anulado ? null : n);
    filas.push([fecha(x.fecha), texto(x.recibo), texto(x.persona), texto(nombreDe(d.articulos, x.articulo)), x.anulado ? texto("") : cantidad(x.cantidad),
      suma(x.moneda === "BOB" ? x.venta : null), suma(x.moneda === "USD" ? x.venta : null), suma(x.costo), suma(x.diferencia), observacion(x, x.venta)]);
  }
  filas.push([texto("Total general", true), texto(""), texto(""), texto(""), cantidad(d.cantidad, true), fuerte(d.bs), fuerte(d.usd), fuerte(d.costo), fuerte(d.diferencia), texto("")]);
  return { nombre: "Ventas de materiales", filas, anchos: [12, 14, 34, 30, 10, 14, 14, 14, 14, 30] };
}

export function hojaCompras(d: Compras, f: Filtros): Hoja {
  const filas: Row[] = cabecera("Compras de materiales por periodo", f, [f.codigo ? `Artículo: ${nombreDe(d.articulos, f.codigo)}` : undefined]);
  filas.push(titulos(["Fecha", "N.º", "Proveedor", "Artículo", "Respaldo", "Pago", "Cantidad", "Costo unitario Bs", "Costo total Bs", "Observación"]));
  let grupo = "";
  for (const x of d.filas) {
    if (x.articulo !== grupo) {
      grupo = x.articulo;
      const g = d.grupos.find((y) => y.codigo === grupo)!;
      filas.push([texto(g.nombre, true), texto(""), texto(""), texto(""), texto(""), texto(""), cantidad(g.cantidad, true), texto(""), fuerte(g.bs), texto("Total del artículo")]);
    }
    const suma = (n: number) => num(x.anulado ? null : n);
    filas.push([fecha(x.fecha), texto(x.recibo), texto(x.persona), texto(nombreDe(d.articulos, x.articulo)), texto(x.respaldo), texto(FORMAS[x.forma]),
      x.anulado ? texto("") : cantidad(x.cantidad), suma(x.unitario), suma(x.costo), observacion({ ...x, moneda: "BOB" }, x.costo)]);
  }
  filas.push([texto("Total general", true), texto(""), texto(""), texto(""), texto(""), texto(""), cantidad(d.cantidad, true), texto(""), fuerte(d.bs), texto("")]);
  return { nombre: "Compras de materiales", filas, anchos: [12, 14, 34, 30, 30, 11, 10, 16, 15, 30] };
}
