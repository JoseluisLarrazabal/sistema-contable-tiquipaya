import { rangos } from "./kardex.ts";

// Lo que devuelve public.frecuencias_reporte. Semana nula en «debe»: la volqueta paga por año.
export type Deuda = { gestion: number; semana: number | null };
// Una gestión pasada sin cuenta de semanas: ni se listan ni está al día.
export type Revision = { gestion: number; estado: "revisar" | "sin_datos" };
export type Pago = { gestion: number; semanas: number[] | null; cantidad: number; anual: boolean; recibo: string; fecha: string };
export type VehiculoFrecuencia = { vehiculo_id: string; codigo: string; modalidad: string; movil: string | null; placa: string | null; titular: string | null; debe: Deuda[]; revisar: Revision[]; pagadas: Pago[] };
export type ReporteFrecuencias = { hoy: string; gestion: number; desde: string; hasta: string; vehiculos: VehiculoFrecuencia[] };

export const FILTROS = {
  deben: { corto: "Deben", titulo: "Frecuencias pendientes" },
  pagaron: { corto: "Pagaron", titulo: "Frecuencias pagadas" },
  todos: { corto: "Todos", titulo: "Frecuencias: deben y pagaron" },
} as const;
export type Filtro = keyof typeof FILTROS;
export const leerFiltro = (v: unknown): Filtro => (typeof v === "string" && Object.hasOwn(FILTROS, v) ? (v as Filtro) : "deben");

const limpiar = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[\s-]+/g, "");

// Búsqueda simple de la lista: placa (con o sin espacio), código, móvil o titular, sin importar tildes ni mayúsculas.
export function filtrarVehiculos<T extends { placa: string | null; codigo: string; titular: string | null; movil?: string | null }>(filas: T[], texto: string): T[] {
  const q = limpiar(texto);
  return q ? filas.filter((f) => limpiar(`${f.placa ?? ""} ${f.codigo} ${f.titular ?? ""} ${f.movil ? `móvil${f.movil}` : ""}`).includes(q)) : filas;
}

export const porFiltro = (filas: VehiculoFrecuencia[], f: Filtro) =>
  f === "deben" ? filas.filter((v) => v.debe.length || v.revisar.length) : f === "pagaron" ? filas.filter((v) => v.pagadas.length) : filas;

const de = (gestion: number, actual: number) => (gestion === actual ? "" : ` de ${gestion}`);

// «1 a 3, 5 · 40 de 2026»: cuáles semanas debe, con el año si no son de la gestión en curso.
export function textoDebe(debe: Deuda[], actual: number, revisar: Revision[] = []): string {
  const partes: [number, string][] = [...new Set(debe.map((d) => d.gestion))].map((g) => {
    const semanas = debe.filter((d) => d.gestion === g).flatMap((d) => (d.semana === null ? [] : [d.semana]));
    return [g, semanas.length ? `${rangos(semanas)}${de(g, actual)}` : `Gestión ${g} (año)`];
  });
  for (const r of revisar) partes.push([r.gestion, `${r.gestion} ${r.estado === "revisar" ? "por revisar" : "sin datos"}`]);
  return partes.sort((a, b) => a[0] - b[0]).map((p) => p[1]).join(" · ");
}

// Lo que cubrió un recibo. Sin semanas anotadas (cobros por cantidad) solo se sabe cuántas.
export const textoPago = (p: Pago, actual: number) =>
  p.anual ? `Gestión ${p.gestion} (año)` : p.semanas?.length ? `${rangos(p.semanas)}${de(p.gestion, actual)}` : `${p.cantidad} semanas de ${p.gestion}`;

// El total suma lo que se ve. La volqueta cuenta años, no semanas.
export function totales(filas: VehiculoFrecuencia[]) {
  const debe = filas.flatMap((v) => v.debe);
  const pagadas = filas.flatMap((v) => v.pagadas);
  return {
    vehiculos: filas.length,
    semanas: debe.filter((d) => d.semana !== null).length,
    anios: debe.filter((d) => d.semana === null).length,
    pagadas: pagadas.filter((p) => !p.anual).reduce((n, p) => n + p.cantidad, 0),
    aniosPagados: pagadas.filter((p) => p.anual).length,
  };
}
