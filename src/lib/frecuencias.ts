import { rangos } from "./kardex.ts";

// Lo que devuelven public.frecuencias_reporte y public.hojas_reporte. Semana nula en «debe»: la volqueta paga por año.
// derecho: semana de derecho al trabajo en un vehículo de hoja de ruta.
export type Deuda = { gestion: number; semana: number | null; derecho?: boolean };
// Hojas que le faltan de una gestión pasada: se nivelan por cantidad, sin número de semana.
export type Nivelar = { gestion: number; hojas: number };
// Una gestión pasada sin cuenta de semanas: ni se listan ni está al día.
export type Revision = { gestion: number; estado: "revisar" | "sin_datos" };
export type Pago = { gestion: number; semanas: number[] | null; cantidad: number; anual: boolean; recibo: string; fecha: string };
export type VehiculoFrecuencia = { vehiculo_id: string; codigo: string; modalidad: string; movil: string | null; placa: string | null; titular: string | null; debe: Deuda[]; revisar: Revision[]; pagadas: Pago[]; linea?: string | null; nivelar?: Nivelar[] };
export type ReporteFrecuencias = { hoy: string; gestion: number; desde: string; hasta: string; vehiculos: VehiculoFrecuencia[] };

export const VISTAS = { hojas: "Hojas de ruta", frecuencias: "Frecuencias" } as const;
export type Vista = keyof typeof VISTAS;
export const leerVista = (v: unknown): Vista => (v === "frecuencias" ? v : "hojas");

export const FILTROS = {
  deben: { corto: "Deben", titulo: { hojas: "Hojas de ruta pendientes", frecuencias: "Frecuencias pendientes" } },
  pagaron: { corto: "Pagaron", titulo: { hojas: "Hojas de ruta pagadas", frecuencias: "Frecuencias pagadas" } },
  todos: { corto: "Todos", titulo: { hojas: "Hojas de ruta: deben y pagaron", frecuencias: "Frecuencias: deben y pagaron" } },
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
  f === "deben" ? filas.filter((v) => v.debe.length || v.revisar.length || v.nivelar?.length) : f === "pagaron" ? filas.filter((v) => v.pagadas.length) : filas;

const de = (gestion: number, actual: number) => (gestion === actual ? "" : ` de ${gestion}`);

// «1 a 3, 5 · 40 de 2026»: cuáles semanas debe, con el año si no son de la gestión en curso.
export function textoDebe(debe: Deuda[], actual: number, revisar: Revision[] = [], nivelar: Nivelar[] = []): string {
  const partes: [number, string][] = [...new Set(debe.map((d) => d.gestion))].map((g) => {
    const suyas = debe.filter((d) => d.gestion === g);
    const semanas = (derecho: boolean) => suyas.flatMap((d) => (d.semana === null || !!d.derecho !== derecho ? [] : [d.semana]));
    const [propias, derecho] = [semanas(false), semanas(true)];
    const texto = [propias.length ? rangos(propias) : "", derecho.length ? `Derecho al trabajo: ${rangos(derecho)}` : ""].filter(Boolean).join(" · ");
    return [g, texto ? `${texto}${de(g, actual)}` : `Gestión ${g} (año)`];
  });
  for (const n of nivelar) partes.push([n.gestion, `${n.hojas} por nivelar de ${n.gestion}`]);
  for (const r of revisar) partes.push([r.gestion, `${r.gestion} ${r.estado === "revisar" ? "por revisar" : "sin datos"}`]);
  return partes.sort((a, b) => a[0] - b[0]).map((p) => p[1]).join(" · ");
}

// Lo que cubrió un recibo. Sin semanas anotadas (cobros por cantidad) solo se sabe cuántas.
export const textoPago = (p: Pago, actual: number) =>
  p.anual ? `Gestión ${p.gestion} (año)` : p.semanas?.length ? `${rangos(p.semanas)}${de(p.gestion, actual)}` : `${p.cantidad} semanas de ${p.gestion}`;

// Cuántas debe un vehículo: semanas (o años) con número más las hojas por nivelar.
export const cuantasDebe = (v: VehiculoFrecuencia) => v.debe.length + (v.nivelar ?? []).reduce((n, x) => n + x.hojas, 0);

// El total suma lo que se ve. La volqueta cuenta años, no semanas.
export function totales(filas: VehiculoFrecuencia[]) {
  const debe = filas.flatMap((v) => v.debe);
  const pagadas = filas.flatMap((v) => v.pagadas);
  return {
    vehiculos: filas.length,
    semanas: filas.reduce((n, v) => n + cuantasDebe(v), 0) - debe.filter((d) => d.semana === null).length,
    anios: debe.filter((d) => d.semana === null).length,
    pagadas: pagadas.filter((p) => !p.anual).reduce((n, p) => n + p.cantidad, 0),
    aniosPagados: pagadas.filter((p) => p.anual).length,
  };
}

// Lunes de la semana del 1 de enero.
// shortcut: igual que app.inicio_gestion sin calendario propio (gestion_hojas, que ninguna pantalla configura); si se usa, que el reporte devuelva el inicio.
export function inicioGestion(gestion: number): string {
  const d = new Date(Date.UTC(gestion, 0, 1));
  d.setUTCDate(1 - ((d.getUTCDay() + 6) % 7));
  return d.toISOString().slice(0, 10);
}

// El inicio de la gestión en curso: es la del domingo de esta semana (la que contiene el 1 de enero ya es del año nuevo).
export function inicioEnCurso(hoy: string): string {
  const d = new Date(`${hoy}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + 6 - ((d.getUTCDay() + 6) % 7));
  return inicioGestion(d.getUTCFullYear());
}

// Lo que queda fuera al mostrar solo la gestión en curso, a partir del reporte completo, por vehículos. Deudas: las de gestiones
// anteriores («por revisar» o sin datos no es deber: se cuenta aparte). Pagos: los cobrados antes de que empiece.
export function avisoAnteriores(d: ReporteFrecuencias, f: Filtro = "todos"): string | null {
  const antes = (x: { gestion: number }) => x.gestion < d.gestion;
  const inicio = inicioGestion(d.gestion);
  const deben = f === "pagaron" ? [] : d.vehiculos.filter((v) => v.debe.some(antes) || v.nivelar?.some(antes));
  const revisar = f === "pagaron" ? 0 : d.vehiculos.filter((v) => !deben.includes(v) && v.revisar.some(antes)).length;
  const pagaron = f === "deben" ? 0 : d.vehiculos.filter((v) => v.pagadas.some((p) => p.fecha < inicio)).length;
  const de = (n: number, uno: string, varios: string) => (n ? [`${n} ${n === 1 ? `vehículo ${uno}` : `vehículos ${varios}`}`] : []);
  const deudas = [...de(deben.length, "debe", "deben"), ...de(revisar, "está por revisar o sin datos", "están por revisar o sin datos")];
  const cobros = de(pagaron, "tiene pagos", "tienen pagos");
  const partes = [
    ...(deudas.length ? [`Solo la gestión en curso: no incluye gestiones anteriores, donde ${deudas.join("; ")}.`] : []),
    ...(cobros.length ? [`${cobros[0]} cobrados antes del ${inicio.split("-").reverse().join("/")}, que no están aquí.`] : []),
  ];
  return partes.join(" ") || null;
}
