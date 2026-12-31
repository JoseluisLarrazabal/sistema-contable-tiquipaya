// Informes por periodo (otros ingresos, egresos y ventas y compras de materiales): lo que devuelve la base y cómo se leen los filtros de la dirección.
// Las cifras vienen hechas de public.informe_movimientos, informe_ventas_materiales e informe_compras_materiales: aquí no se suma nada.
import { atajos, validarPeriodo } from "./reportes.ts";

export const POR_PAGINA = 1000; // líneas por página en pantalla e impresión
export const MAX_LINEAS_EXCEL = 50_000; // shortcut: un solo archivo en memoria; pasado esto se pide por meses

export type Codigo = { codigo: string; nombre: string };
type Fila = { id: string; n: number; fecha: string; recibo: string; persona: string | null; moneda: "BOB" | "USD"; cantidad: number; anulado: boolean; anula: string | null };
export type FilaMovimiento = Fila & { placa: string | null; concepto: string; medio: string; importe: number };
export type GrupoMovimiento = Codigo & { cantidad: number; bs: number; usd: number };
export type Movimientos = { lineas: number; anuladas: number; bs: number; usd: number; grupos: GrupoMovimiento[]; conceptos: Codigo[]; medios: Codigo[]; filas: FilaMovimiento[] };
export type FilaVenta = Fila & { articulo: string; venta: number; costo: number; diferencia: number | null };
export type GrupoVenta = Codigo & { cantidad: number; bs: number; usd: number; costo: number; diferencia: number };
export type Ventas = { lineas: number; anuladas: number; cantidad: number; bs: number; usd: number; costo: number; diferencia: number; grupos: GrupoVenta[]; articulos: Codigo[]; filas: FilaVenta[] };
export type FilaCompra = Omit<Fila, "moneda"> & { articulo: string; respaldo: string | null; forma: "contado" | "credito"; unitario: number; costo: number };
export type GrupoCompra = Codigo & { cantidad: number; bs: number };
export type Compras = { lineas: number; anuladas: number; cantidad: number; bs: number; grupos: GrupoCompra[]; articulos: Codigo[]; filas: FilaCompra[] };
export const FORMAS = { contado: "Contado", credito: "Por pagar" } as const;

export type Filtros = { desde: string; hasta: string; codigo?: string; medio?: string; pagina: number };
export type Entrada = ({ ok: true } & Filtros) | { ok: false; mensaje: string; desde: string; hasta: string; codigo?: string; medio?: string };

// Sin fechas: el mes en curso. `clave` es el nombre del filtro propio del informe (concepto o articulo).
export function leerFiltros(q: (k: string) => string | null | undefined, hoy: string, clave: "concepto" | "articulo"): Entrada {
  let desde = q("desde")?.trim() || undefined;
  let hasta = q("hasta")?.trim() || undefined;
  if (!desde && !hasta) [desde, hasta] = [`${hoy.slice(0, 8)}01`, hoy];
  const p = validarPeriodo(desde, hasta, hoy, 366);
  const propios = { codigo: q(clave) || undefined, medio: q("medio") || undefined }; // se conservan aunque el periodo esté mal
  if (!p.ok) return { ok: false, mensaje: p.mensaje, desde: desde ?? "", hasta: hasta ?? "", ...propios };
  const n = q("pagina") ?? "";
  return { ok: true, desde: p.desde, hasta: p.hasta, ...propios, pagina: /^[1-9]\d{0,4}$/.test(n) ? Number(n) : 1 };
}

export function consulta(f: Omit<Filtros, "pagina"> & { pagina?: number }, clave: "concepto" | "articulo"): string {
  return String(new URLSearchParams({ desde: f.desde, hasta: f.hasta, ...(f.codigo && { [clave]: f.codigo }), ...(f.medio && { medio: f.medio }), ...(f.pagina && f.pagina > 1 && { pagina: String(f.pagina) }) }));
}

export const atajosInforme = (hoy: string) => [...atajos(hoy), { etiqueta: "Este año", desde: `${hoy.slice(0, 4)}-01-01`, hasta: hoy }];
export const nombreDe = (lista: Codigo[], codigo: string | undefined) => (codigo ? lista.find((c) => c.codigo === codigo)?.nombre ?? codigo : undefined);
export const paginas = (lineas: number) => Math.max(1, Math.ceil(lineas / POR_PAGINA));

export const TIPOS = {
  ingresos: { titulo: "Otros ingresos por periodo", volver: "/ingresos", volverA: "Otros ingresos", ruta: "/ingresos/reporte", archivo: "otros-ingresos", persona: "Pagador" },
  egresos: { titulo: "Egresos por periodo", volver: "/egresos", volverA: "Egresos", ruta: "/egresos/reporte", archivo: "egresos", persona: "Beneficiario" },
} as const;
export type Tipo = keyof typeof TIPOS;
