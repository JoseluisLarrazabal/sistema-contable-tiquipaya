// Planilla de sueldos: tipos de lo que devuelve la base, textos y hoja de Excel. Los importes los calcula la base; aquí solo se suman para el pie.
import type { Row } from "write-excel-file/node";
import { aCentavos } from "./dinero.ts";
import { dinero } from "./reportes.ts";
import { num, texto, type HojaExcel } from "./reportes-excel.ts";

export type Clase = "ingreso" | "descuento";
export type Item = { clase: Clase; codigo: string; nombre: string; importe: number; porcentaje?: number; deuda?: string };
export type ResultadoLinea = {
  nombre: string; documento: string | null; cargo: string | null; ingreso: string; retiro: string | null;
  haber_basico: number | null; dias: number; haber: number; conceptos: Item[]; ganado: number; descuentos: number; liquido: number;
  meses?: MesPromedio[] | null; promedio_motivo?: string | null; // solo aguinaldo: de dónde sale el promedio (haber_basico)
  tramos?: { desde: string; haber_basico: number; dias: number }[]; // solo si el haber cambió dentro del mes
};
export const haberTexto = (r: ResultadoLinea, importe: (n: number) => string = dinero) =>
  r.tramos ? r.tramos.map((t) => `${importe(t.haber_basico)} (${t.dias} ${t.dias === 1 ? "día" : "días"})`).join(" y ") : r.haber_basico === null ? "—" : importe(r.haber_basico);
// «el periodo de la fecha 31/01/2027 está cerrado» no dice qué hacer.
export const conQueHacer = (error: string) => error.replace(/^el periodo de la fecha (\S+) está (cerrado|en revisión)\.?$/i,
  (_, fecha, estado) => `El mes de la fecha ${fecha} está ${estado}. ${estado === "cerrado" ? "Reábrelo" : "Vuelve a abrirlo"} en Contabilidad, Cierre de mes, y repite.`);
export type MesPromedio = { mes: string; haber: number; otros: number; ganado: number };
export type Novedad = { concepto: string; importe: number; obligacion_id?: string };
export type Deuda = { id: string; codigo: string; descripcion: string | null; saldo: number };
// Las de un borrador traen error, aviso, novedades y deudas; las de una aprobada, la deuda por el líquido y cuánto falta pagar.
export type Linea = {
  trabajador_id: string; resultado: ResultadoLinea; error?: string | null; aviso?: string | null; dias?: number | null; promedio?: number | null; promedio_motivo?: string | null; novedades?: Novedad[]; deudas?: Deuda[];
  obligacion_id?: string | null; deuda?: string | null; por_pagar?: number | null;
};
// Las deudas que se pueden elegir en una fila: la que ya estaba puesta sigue en la lista aunque se haya pagado; si se perdiera, el descuento quedaría suelto.
export const opcionesDeuda = (deudas: Deuda[], puesta: string) => [
  ...deudas.map((d) => ({ id: d.id, texto: `${d.codigo}: debe Bs ${dinero(d.saldo)}` })),
  ...(puesta && !deudas.some((d) => d.id === puesta) ? [{ id: puesta, texto: "Deuda sin saldo: quita esta fila" }] : []),
];
export type EstadoPlanilla = "borrador" | "aprobada" | "anulada";
export type ClasePlanilla = "mensual" | "aguinaldo";
export type Planilla = {
  id: string; clase: ClasePlanilla; mes: string; estado: EstadoPlanilla; fecha: string | null; total: number | null; asiento_id: string | null; asiento_numero: number | null;
  anulada_motivo: string | null; aprobada_por: string | null; encabezado: string | null; sin_cuenta: string | null; lineas: Linea[];
  conceptos: { codigo: string; nombre: string; clase: Clase }[];
  huella: string | null; // del borrador: al aprobar, la base comprueba que el cálculo sea el mismo que se vio
  faltan: string | null; en_promedio: string | null; // nombres: quién no está en la aprobada; qué finiquitos usaron este mes
};
export const ESTADO_PLANILLA: Record<EstadoPlanilla, string> = { borrador: "Sin aprobar", aprobada: "Aprobada", anulada: "Anulada" };

const MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];
export const mesTexto = (mes: string) => `${MESES[Number(mes.slice(5, 7)) - 1]} de ${mes.slice(0, 4)}`;

// Lo que cambia entre la planilla del mes y la del aguinaldo.
export const TEXTOS: Record<ClasePlanilla, { hoja: string; base: string; dias: string; rubro: string }> = {
  mensual: { hoja: "Planilla de sueldos", base: "Haber básico", dias: "Días", rubro: "Sueldo" },
  aguinaldo: { hoja: "Planilla de aguinaldos", base: "Promedio", dias: "Días del año", rubro: "Aguinaldo" },
};
// La boleta va en media hoja carta: cuándo necesita letra chica. Con letra normal entran 7 renglones de importes; cada vez que un dato
// (nombre, cargo, haber por tramos) pasa a otra línea, más o menos cada 24 letras, ocupa uno. El encabezado cabe al lado del emblema
// hasta 4 líneas: desde ahí, cada línea de más (una larga se parte cada 64 letras) ocupa otro.
export const boletaDensa = (renglones: number, encabezado: string | null, datos: string[] = []) =>
  renglones + Math.max((encabezado?.split("\n").reduce((n, l) => n + Math.ceil(l.length / 64), 0) ?? 0) - 4, 0) + datos.reduce((n, d) => n + Math.floor(d.length / 24), 0) > 7;
export const periodoPlanilla = (p: { clase: ClasePlanilla; mes: string }) => (p.clase === "mensual" ? mesTexto(p.mes) : `gestión ${p.mes.slice(0, 4)}`);
export const tituloPlanilla = (p: { clase: ClasePlanilla; mes: string }) => (p.clase === "mensual" ? `Sueldos de ${mesTexto(p.mes)}` : `Aguinaldos de ${p.mes.slice(0, 4)}`);

// El mes en curso y los anteriores, como primer día de cada mes.
export function mesesPlanilla(hoy: string, cuantos = 13): string[] {
  const n = Number(hoy.slice(0, 4)) * 12 + Number(hoy.slice(5, 7)) - 1;
  return Array.from({ length: cuantos }, (_, i) => `${Math.floor((n - i) / 12)}-${String(((n - i) % 12) + 1).padStart(2, "0")}-01`);
}

const suma = (r: ResultadoLinea[], de: (x: ResultadoLinea) => number) => r.reduce((s, x) => s + aCentavos(de(x)), 0) / 100;
export const totalesPlanilla = (r: ResultadoLinea[]) => ({ haber: suma(r, (x) => x.haber), ganado: suma(r, (x) => x.ganado), descuentos: suma(r, (x) => x.descuentos), liquido: suma(r, (x) => x.liquido) });

// Una columna por concepto usado; el mismo concepto dos veces en una persona se suma en su celda.
export const columnas = (r: ResultadoLinea[], clase: Clase) =>
  [...new Map(r.flatMap((x) => x.conceptos).filter((c) => c.clase === clase).map((c) => [c.codigo, c.nombre])).entries()].map(([codigo, nombre]) => ({ codigo, nombre }));
export const importeDe = (r: ResultadoLinea, codigo: string) => r.conceptos.filter((c) => c.codigo === codigo).reduce((s, c) => s + aCentavos(c.importe), 0) / 100;

export function hojaPlanilla(p: Pick<Planilla, "clase" | "mes" | "estado">, r: ResultadoLinea[], org: string): HojaExcel {
  const mas = columnas(r, "ingreso"), menos = columnas(r, "descuento"), t = totalesPlanilla(r);
  const total = (codigo: string) => num(suma(r, (x) => importeDe(x, codigo)), undefined, true);
  const filas: Row[] = [
    [texto(org)], [texto(`${TEXTOS[p.clase].hoja}, ${periodoPlanilla(p)}${p.estado === "aprobada" ? "" : ` (${ESTADO_PLANILLA[p.estado].toLowerCase()})`}`, true)], [texto("En bolivianos")], [],
    ["N.º", "Nombre", "Documento", "Cargo", TEXTOS[p.clase].base, TEXTOS[p.clase].dias, TEXTOS[p.clase].rubro, ...mas.map((c) => c.nombre), "Total ganado", ...menos.map((c) => c.nombre), "Total descuentos", "Líquido pagable"].map((h) => texto(h, true)),
    ...r.map((x, i) => [num(i + 1, "0"), texto(x.nombre), texto(x.documento), texto(x.cargo), x.tramos ? texto(haberTexto(x)) : num(x.haber_basico), num(x.dias, "0"), num(x.haber), ...mas.map((c) => num(importeDe(x, c.codigo))), num(x.ganado),
      ...menos.map((c) => num(importeDe(x, c.codigo))), num(x.descuentos), num(x.liquido)]),
    [texto(""), texto("Total", true), texto(""), texto(""), texto(""), texto(""), num(t.haber, undefined, true), ...mas.map((c) => total(c.codigo)), num(t.ganado, undefined, true), ...menos.map((c) => total(c.codigo)),
      num(t.descuentos, undefined, true), num(t.liquido, undefined, true)],
  ];
  return { nombre: "Planilla", horizontal: true, fijas: 5, anchos: [6, 34, 16, 22, 14, 8, 14, ...mas.map(() => 16), 14, ...menos.map(() => 16), 16, 16], filas };
}

// Los ingresos y descuentos de una persona, tal como llegan del formulario: una fila vacía se ignora.
export type FilaNovedad = { concepto: string; importe: number | null; deuda: string; escrito: string };
export function novedades(filas: FilaNovedad[], falta = "elige el concepto"): { ok: true; lista: Novedad[] } | { ok: false; error: string } {
  const lista: Novedad[] = [];
  for (const [i, f] of filas.entries()) {
    if (!f.concepto && !f.escrito && !f.deuda) continue;
    if (!f.concepto) return { ok: false, error: `Fila ${i + 1}: ${falta}.` };
    if (!f.importe) return { ok: false, error: `Fila ${i + 1}: escribe un importe mayor que cero, con hasta 2 decimales.` };
    lista.push({ concepto: f.concepto, importe: f.importe / 100, ...(f.deuda && { obligacion_id: f.deuda }) });
  }
  return { ok: true, lista };
}
