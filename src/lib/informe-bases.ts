// Informe económico a las bases (CC-02): tipos de lo que devuelve la base y la agrupación por rubro. Las cifras vienen hechas de la base.
import { aCentavos } from "./dinero.ts";
import type { Pendientes } from "./libros.ts";
import { dinero, sumarDias } from "./reportes.ts";

export type Seccion = "ingresos" | "egresos" | "otros";
export type DocInforme = { fecha: string; asiento: number; recibo: string | null; persona: string | null; glosa: string; fondo: string | null; bs: number };
export type CuentaInforme = { seccion: Seccion; rubro: string; codigo: string; nombre: string; bs: number; entra: number; sale: number; docs: DocInforme[] | null };
export type FondoInforme = { codigo: string | null; nombre: string; ingresos: number; egresos: number; resultado: number };
export type CajaInforme = { nombre: string; moneda: "BOB" | "USD"; ahorro: boolean; antes: number; final: number; antes_me: number; final_me: number };
export type Informe = { desde: string; hasta: string; total: { antes: number; ingresos: number; egresos: number; otros: number; final: number; diferencia: number };
  cuentas: CuentaInforme[]; fondos: FondoInforme[]; cajas: CajaInforme[]; traspasos: { de: string; a: string; cantidad: number; bs: number }[];
  filas: number; excede: boolean; devengadas: string[]; apertura_corregida: boolean; pendientes: Pendientes };

export const TITULO_INFORME = "Informe económico";
export const MAX_DIAS_INFORME = 366;
export const SECCIONES: Record<Seccion, { titulo: string; total: string }> = {
  ingresos: { titulo: "Ingresos", total: "Total ingresos" },
  egresos: { titulo: "Egresos", total: "Total egresos" },
  otros: { titulo: "Entró o salió, pero no es ingreso ni gasto", total: "Total de estos movimientos" },
};
export const CLAVES_SECCION = Object.keys(SECCIONES) as Seccion[];

const suma = (xs: { bs: number }[]) => xs.reduce((s, x) => s + aCentavos(x.bs), 0) / 100;
export type RubroInforme = { rubro: string; bs: number; entra: number; sale: number; cuentas: CuentaInforme[] };
// Un rubro de una sola cuenta con su mismo nombre no se escribe dos veces en el detalle.
export const conRubro = (r: RubroInforme) => r.cuentas.length > 1 || r.cuentas[0].nombre !== r.rubro;
// Rubros de una sección en el orden del plan (el de su primera cuenta), cada uno con su subtotal.
export function rubros(d: Informe, seccion: Seccion): RubroInforme[] {
  const r = new Map<string, CuentaInforme[]>();
  for (const c of d.cuentas) if (c.seccion === seccion) r.set(c.rubro, [...(r.get(c.rubro) ?? []), c]);
  return [...r].map(([rubro, cuentas]) => ({ rubro, bs: suma(cuentas), entra: suma(cuentas.map((c) => ({ bs: c.entra }))), sale: suma(cuentas.map((c) => ({ bs: c.sale }))), cuentas }));
}
export const totalFondos = (d: Informe) => ({ ingresos: suma(d.fondos.map((f) => ({ bs: f.ingresos }))), egresos: suma(d.fondos.map((f) => ({ bs: f.egresos }))), resultado: suma(d.fondos.map((f) => ({ bs: f.resultado }))) });
export const deAhorro = (d: Informe) => suma(d.cajas.filter((c) => c.ahorro).map((c) => ({ bs: c.final })));
// En «no es ingreso ni gasto», lo que entró y lo que salió de un mismo rubro: solo el neto escondería movimientos.
export const entraSale = (s: Seccion, r: RubroInforme) => (s === "otros" && r.entra !== 0 && r.sale !== 0 ? `entró ${dinero(r.entra)}, salió ${dinero(r.sale)}` : "");

export const NOTAS_INFORME = [
  "Cuenta el dinero cobrado y pagado en el periodo, no lo que se debe.",
  "El cobro de una deuda va al ingreso que la originó. Lo rendido o perdonado de un dinero entregado aparece como gasto y, por la misma cifra, como devuelto.",
];
export const avisoDiferencia = (d: Informe) => (aCentavos(d.total.diferencia) === 0 ? null
  : `No cuadra: el saldo de cajas y bancos en el libro difiere en Bs ${dinero(d.total.diferencia)} de lo que explica este informe. No lo presentes y avisa a soporte.`);

export const avisosInforme = (d: Informe) => [
  avisoDiferencia(d),
  d.apertura_corregida && "Los saldos de apertura se corrigieron después de este periodo: el saldo todavía incluye los anteriores. Usa un periodo que llegue hasta la fecha de la corrección.",
  d.devengadas.length > 0 && `En «no es ingreso ni gasto» hay pagos de ${d.devengadas.join(", ")}: su gasto se registró aparte, sin mover caja, y no está en los egresos ni en los fondos.`,
].filter((x) => typeof x === "string");

// Las bases se reúnen cada dos o tres meses: además del mes en curso, meses completos.
export function atajosInforme(hoy: string): { etiqueta: string; desde: string; hasta: string }[] {
  const [a, m] = [Number(hoy.slice(0, 4)), Number(hoy.slice(5, 7))];
  const inicio = (atras: number) => new Date(Date.UTC(a, m - 1 - atras, 1)).toISOString().slice(0, 10);
  const fin = sumarDias(inicio(0), -1);
  return [{ etiqueta: "Este mes", desde: inicio(0), hasta: hoy }, { etiqueta: "Mes pasado", desde: inicio(1), hasta: fin }, { etiqueta: "Últimos 2 meses", desde: inicio(2), hasta: fin },
    { etiqueta: "Últimos 3 meses", desde: inicio(3), hasta: fin }, { etiqueta: "Este año", desde: `${a}-01-01`, hasta: hoy }];
}
export type Version = "resumen" | "detalle";
export const rutaInforme = (v: Version, p?: { desde: string; hasta: string }) => `/reportes/bases?${new URLSearchParams({ v, ...(p && { desde: p.desde, hasta: p.hasta }) })}`;
