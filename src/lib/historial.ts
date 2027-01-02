// Historial anterior (lo cobrado y pagado en el sistema viejo, 2022-2026): filtros de la URL y tipos de lo que devuelven public.anterior_*.
import { formatearFecha } from "./buscar.ts";
import { fechaReal } from "./fechas.ts";

export const VISTAS = { movimientos: "Cobros y pagos", resumen: "Por año y concepto", asientos: "Asientos" } as const;
export const TIPOS = { cobro: "Cobro", egreso: "Egreso", devolucion_ahorro: "Devolución de ahorro" } as const;
export const POR_PAGINA = { movimientos: 100, asientos: 50 };

export type Vista = keyof typeof VISTAS;
export type Tipo = keyof typeof TIPOS;
export type Filtros = { v: Vista; desde?: string; hasta?: string; tipo?: Tipo; concepto?: string; q?: string; anulados?: boolean; vehiculo?: string; persona?: string; pagina: number };

export type Opciones = { conceptos: string[]; primera: string | null; ultima: string | null };
export type Movimiento = {
  base: number; tipo: Tipo; origen_id: number; linea: number; fecha: string; gestion: number | null; serie: string | null; numero: string | null; anulado: boolean;
  nombre: string | null; placa: string | null; codigo: string | null; concepto: string; detalle: string | null; cantidad: number | null; importe: number; medio: string | null;
};
export type Consulta = { filas: Movimiento[]; total: number; anulados: number; ingresos: number; egresos: number; devoluciones: number };
export type Resumen = { anio: number; tipo: Tipo; concepto: string; lineas: number; importe: number }[];
export type LineaAsiento = { cuenta: string | null; nombre: string | null; glosa: string | null; debe: number; haber: number };
export type Asiento = { base: number; origen_id: number; fecha: string; tipo: string | null; numero: string | null; glosa: string | null; debe: number; haber: number; lineas: LineaAsiento[] };
export type Asientos = { filas: Asiento[]; total: number; debe: number; haber: number };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Param = string | string[] | undefined;
const uno = (v: Param) => (Array.isArray(v) ? v[0] : v)?.trim() || undefined;

export function leerFiltros(sp: Record<string, Param>): { filtros: Filtros; errores: string[] } {
  const errores: string[] = [];
  const v = uno(sp.v);
  const filtros: Filtros = { v: v && Object.hasOwn(VISTAS, v) ? (v as Vista) : "movimientos", pagina: 1 };
  for (const k of ["desde", "hasta"] as const) {
    const f = uno(sp[k]);
    if (f === undefined) continue;
    if (fechaReal(f)) filtros[k] = f;
    else errores.push(`La fecha «${f}» no es válida.`);
  }
  if (filtros.desde && filtros.hasta && filtros.desde > filtros.hasta) errores.push("La fecha «Desde» es posterior a la fecha «Hasta».");
  const t = uno(sp.t);
  if (t !== undefined) {
    if (Object.hasOwn(TIPOS, t)) filtros.tipo = t as Tipo;
    else errores.push("El filtro «Tipo» no es válido. Elígelo de la lista.");
  }
  // El concepto va tal como vino del sistema viejo, sin recortar: la base lo compara entero.
  const concepto = Array.isArray(sp.c) ? sp.c[0] : sp.c;
  if (concepto) filtros.concepto = concepto;
  const q = uno(sp.q);
  if (q !== undefined) {
    if (q.length > 80) errores.push("Para buscar escribe hasta 80 letras o números.");
    filtros.q = q.slice(0, 80);
  }
  if (uno(sp.a) === "1") filtros.anulados = true;
  for (const k of ["vehiculo", "persona"] as const) {
    const id = uno(sp[k]);
    if (id === undefined) continue;
    if (UUID.test(id)) filtros[k] = id.toLowerCase();
    else errores.push("El enlace no es válido: vuelve a entrar desde la ficha.");
  }
  const p = Number(uno(sp.p));
  if (Number.isInteger(p) && p > 1 && p <= 1_000_000) filtros.pagina = p;
  return { filtros, errores };
}

// Los parámetros comunes de anterior_consultar y anterior_resumen.
export const argumentos = (f: Filtros) => ({
  p_desde: f.desde ?? null, p_hasta: f.hasta ?? null, p_tipo: f.tipo ?? null, p_concepto: f.concepto ?? null, p_texto: f.q ?? null,
  p_vehiculo: f.vehiculo ?? null, p_persona: f.persona ?? null,
});

export function rutaHistorial(f: Partial<Filtros>, base = "/reportes/historial"): string {
  const s = new URLSearchParams();
  for (const [k, v] of [["v", f.v === "movimientos" ? undefined : f.v], ["desde", f.desde], ["hasta", f.hasta], ["t", f.tipo], ["c", f.concepto], ["q", f.q],
    ["a", f.anulados ? "1" : undefined], ["vehiculo", f.vehiculo], ["persona", f.persona], ["p", f.pagina && f.pagina > 1 ? String(f.pagina) : undefined]] as const) {
    if (v !== undefined) s.set(k, v);
  }
  return `${base}${s.size ? `?${s}` : ""}`;
}

// La línea que describe lo descargado. Los asientos no filtran por tipo, concepto ni ficha.
export function textoFiltros(f: Filtros): string {
  const periodo = f.desde && f.hasta ? `Del ${formatearFecha(f.desde)} al ${formatearFecha(f.hasta)}`
    : f.desde ? `Desde el ${formatearFecha(f.desde)}` : f.hasta ? `Hasta el ${formatearFecha(f.hasta)}` : "Todas las fechas";
  const deAsientos = f.v === "asientos";
  return [periodo, !deAsientos && f.tipo && TIPOS[f.tipo], !deAsientos && f.concepto, f.q && `Búsqueda: «${f.q}»`,
    f.v === "movimientos" && f.anulados && "Con anulados", !deAsientos && f.vehiculo && "Solo un vehículo", !deAsientos && f.persona && "Solo una persona"].filter(Boolean).join(" · ");
}
