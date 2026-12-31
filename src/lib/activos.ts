// Depreciación y reporte de activos fijos: formas que devuelve la base, los meses que se pueden depreciar y la hoja de Excel.
import { aCentavos } from "./dinero.ts";
import { formatearFecha } from "./buscar.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { sumarDias } from "./reportes.ts";

export type Previa = { activo_id: string; codigo: string; nombre: string; categoria: string; costo: number; acumulada: number; meses: number; importe: number; falta: "cuentas" | "fondo" | "vida" | null; sin_compra: boolean };
export type Depreciacion = { id: string; hasta: string; activos: number; total: number; asiento_id: string; asiento_numero: number; creado: string; por: string | null; anulada_motivo: string | null };
export type ActivoReporte = { codigo: string; nombre: string; categoria: string; vida: number | null; deprecia: boolean; fecha_compra: string; ubicacion: string | null; responsable: string | null; costo: number; mejoras: number; residual: number; periodo: number; acumulada: number; deterioro: number };
// «periodo_bajas»: lo depreciado en el año por activos ya dados de baja. Una fila del cuadre sin cuenta no tiene libros con qué compararse.
export type TipoMovimiento = "mejora" | "reclasificacion" | "deterioro";
// «de» y «a»: las categorías de una reclasificación.
type Movimiento = { tipo: TipoMovimiento; fecha: string; importe: number; motivo: string; de: string | null; a: string | null; asiento_id: string | null; asiento: number | null };
export type Reporte = { fecha: string; activos: ActivoReporte[]; periodo_bajas: number; movimientos: (Movimiento & { codigo: string; nombre: string })[]; cuadre: { cuenta: string | null; nombre: string | null; registro: number; libros: number | null }[] };
export type Configuracion = {
  ganancia: string | null; perdida: string | null; deterioro: string | null; deterioro_acumulado: string | null; cuentas: { codigo: string; nombre: string; para: "activo" | "acumulada" | "ingreso" | "gasto" }[];
  fondos: { codigo: string; nombre: string; cerrado: boolean }[]; recibos: { id: string; recibo: string; fecha: string; importe: number }[];
};
type Historial = { cuando: string; quien: string | null; motivo: string | null; campos: { campo: string; antes: string | null; despues: string | null }[] }[];
export type Ficha = { cambios: Historial; movimientos: (Movimiento & { id: string; acumulada: number; vida: number | null; anulada: string | null; quien: string | null })[]; depreciaciones: { hasta: string; meses: number; importe: number; asiento_id: string; asiento: number }[] };

export const CAMPOS: Record<string, string> = {
  nombre: "Nombre", ubicacion: "Ubicación", responsable: "Responsable", estado: "Estado", categoria: "Categoría", fecha_compra: "Fecha de compra", costo: "Costo",
  dep_inicial: "Ya depreciado", dep_inicial_hasta: "Depreciado hasta", baja_fecha: "Fecha de baja",
  en_uso_desde: "Disponible desde", valor_residual: "Valor residual", vida_util_anios: "Vida útil propia (años)", vida_categoria: "Vida útil de la categoría (años)",
};

// Lo que le falta a una categoría para poder registrar su depreciación; lo que no se deprecia solo necesita la cuenta del costo.
export function faltaCategoria(c: { deprecia: boolean; vida_util_anios: number | null; cuenta_activo: string | null; cuenta_gasto: string | null; cuenta_acumulada: string | null; fondo: string | null }): string[] {
  const pide: [unknown, string][] = c.deprecia
    ? [[c.vida_util_anios, "vida útil"], [c.cuenta_activo, "cuenta del activo"], [c.cuenta_gasto, "cuenta del gasto"], [c.cuenta_acumulada, "cuenta de la depreciación acumulada"], [c.fondo, "fondo"]]
    : [[c.cuenta_activo, "cuenta del activo"]];
  return pide.filter(([v]) => v === null).map(([, nombre]) => nombre);
}

// Los últimos días de mes que ya pasaron (o que son hoy), del más reciente al más viejo.
export function mesesTerminados(hoy: string, cuantos = 24): string[] {
  const r: string[] = [];
  for (let d = sumarDias(hoy, 1); r.length < cuantos; d = r[r.length - 1]) r.push(sumarDias(`${d.slice(0, 7)}-01`, -1));
  return r;
}

export const MOVIMIENTOS: Record<TipoMovimiento, string> = { mejora: "Mejora", reclasificacion: "Reclasificación", deterioro: "Deterioro" };
export const detalleMovimiento = (m: Movimiento) => (m.tipo === "reclasificacion" ? `De ${m.de} a ${m.a}. ${m.motivo}` : m.motivo);

// El valor de un activo de la ficha, en centavos: el costo de compra más sus mejoras, menos lo depreciado y el deterioro.
export function valores(a: { costo: number; mejoras: number; acumulada: number; deterioro: number }) {
  const costo = aCentavos(Number(a.costo)) + aCentavos(Number(a.mejoras));
  return { costo, neto: costo - aCentavos(Number(a.acumulada)) - aCentavos(Number(a.deterioro)) };
}

export function totales(filas: { costo: number; acumulada: number; periodo?: number; deterioro?: number; mejoras?: number }[]) {
  const costo = filas.reduce((s, a) => s + aCentavos(a.costo), 0), acumulada = filas.reduce((s, a) => s + aCentavos(a.acumulada), 0);
  const periodo = filas.reduce((s, a) => s + aCentavos(a.periodo ?? 0), 0);
  const deterioro = filas.reduce((s, a) => s + aCentavos(a.deterioro ?? 0), 0), mejoras = filas.reduce((s, a) => s + aCentavos(a.mejoras ?? 0), 0);
  return { costo, mejoras, periodo, acumulada, deterioro, neto: costo - acumulada - deterioro };
}
// El total del reporte: el gasto del año incluye el de las bajas, para que sea el del Mayor.
export function totalGeneral(r: Reporte) {
  const t = totales(r.activos);
  return { ...t, periodo: t.periodo + aCentavos(r.periodo_bajas) };
}
export const BAJAS = "Depreciación del año de activos dados de baja";
export const coincide = (c: Reporte["cuadre"][number]) => c.libros !== null && aCentavos(c.registro) === aCentavos(c.libros);
// Línea recta: la tasa sale de la vida útil, no se escribe.
export const tasaAnual = (vida: number) => `${String(Math.round(10000 / vida) / 100).replace(".", ",")} %`;
export const porCategoria = (r: Reporte) => [...new Set(r.activos.map((a) => a.categoria))].map((nombre) => ({ nombre, filas: r.activos.filter((a) => a.categoria === nombre) }));

export function hojaActivos(r: Reporte, org: string): HojaExcel {
  const v = texto(""), n = (c: number) => num(c / 100, undefined, true);
  const total = (t: string, s: ReturnType<typeof totales>) => [v, texto(t, true), v, v, v, v, n(s.costo), n(s.mejoras), v, n(s.periodo), n(s.acumulada), n(s.deterioro), n(s.neto)];
  return {
    nombre: "Activos fijos", horizontal: true, anchos: [12, 36, 12, 10, 24, 24, 16, 16, 16, 16, 16, 16, 16], filas: [
      [texto(org)], [texto(`Activos fijos y depreciación al ${formatearFecha(r.fecha)}`, true)], [],
      ["Código", "Activo", "Compra", "Vida (años)", "Ubicación", "Responsable", "Costo Bs", "Mejoras incluidas Bs", "Valor residual Bs", "Dep. del año Bs", "Dep. acumulada Bs", "Deterioro Bs", "Valor neto Bs"].map((h) => texto(h, true)),
      ...porCategoria(r).flatMap((g) => [
        [texto(g.nombre, true)],
        ...g.filas.map((a) => [texto(a.codigo), texto(a.nombre), fecha(a.fecha_compra), a.vida === null ? texto(a.deprecia ? "Falta" : "No se deprecia") : num(a.vida, "0"), texto(a.ubicacion), texto(a.responsable),
          num(a.costo), num(a.mejoras), num(a.residual), num(a.periodo), num(a.acumulada), num(a.deterioro), num(totales([a]).neto / 100)]),
        total(`Total ${g.nombre}`, totales(g.filas)),
      ]),
      ...(r.periodo_bajas ? [[v, texto(BAJAS), v, v, v, v, v, v, v, num(r.periodo_bajas)]] : []),
      total("Total general", totalGeneral(r)), [],
      ...(r.movimientos.length ? [
        [texto("Mejoras, reclasificaciones y deterioro del año", true)], ["Fecha", "Activo", "Qué", "Detalle", "Importe Bs"].map((h) => texto(h, true)),
        ...r.movimientos.map((m) => [fecha(m.fecha), texto(`${m.codigo} ${m.nombre}`), texto(MOVIMIENTOS[m.tipo]), texto(detalleMovimiento(m)), num(m.importe)]), [],
      ] : []),
      [texto("Comparación con los libros", true)], ["Cuenta", "Nombre", "Este registro", "Libros", "Diferencia"].map((h) => texto(h, true)),
      ...r.cuadre.map((c) => [texto(c.cuenta ?? "Sin cuenta elegida"), texto(c.nombre), num(c.registro),
        ...(c.libros === null ? [v, v] : [num(c.libros), num((aCentavos(c.registro) - aCentavos(c.libros)) / 100)])]),
    ],
  };
}

// D.S. 24051, para elegir la vida útil de un bien que su categoría no fija (docs/fuentes/vidas-utiles-activos-2026-12-28.md).
export const VIDAS_REFERENCIA: [bien: string, anios: number][] = [
  ["Edificaciones", 40],
  ["Silos, almacenes y galpones", 20],
  ["Viviendas para el personal", 20],
  ["Muebles y enseres de oficina", 10],
  ["Tinglados y cobertizos de metal", 10],
  ["Alambrados, tranqueras y vallas", 10],
  ["Caminos interiores", 10],
  ["Maquinaria en general", 8],
  ["Equipos e instalaciones", 8],
  ["Vehículos automotores", 5],
  ["Tinglados y cobertizos de madera", 5],
  ["Equipos de computación", 4],
  ["Herramientas en general", 4],
];

// Al agregar la cuenta de un bien al plan: los bienes de cada grupo y su gasto (docs/fuentes/reglas-activos-ceo-2026-12-26.md, secciones 2 y 3).
// Los años salen de la tabla de arriba. Se proponen los dos; quien crea la cuenta puede cambiarlos.
const GRUPOS_BIEN: Record<string, [bien: string, gasto: string, fila?: string][]> = {
  "12302": [["Edificaciones", "6210101"], ["Silos, almacenes y galpones", "6210101"], ["Viviendas para el personal", "6210101"]],
  "12303": [["Tinglados y cobertizos de metal", "6210102"], ["Tinglados y cobertizos de madera", "6210102"], ["Silos, almacenes y galpones", "6210102"],
    ["Alambrados, tranqueras y vallas", "6210102"], ["Caminos interiores", "6210102"]],
  "12308": [["Muebles y enseres de oficina", "6210103"], ["Equipos de computación", "6210104"], ["Equipos de comunicación y radio", "6210105", "Equipos e instalaciones"], ["Equipos e instalaciones", "6210106"],
    ["Maquinaria en general", "6210106"], ["Herramientas en general", "6210106"], ["Vehículos automotores", "6210108"]],
};
export const bienesDe = (codigo: string): { bien: string; anios: number; gasto: string }[] =>
  (GRUPOS_BIEN[codigo.slice(0, 5)] ?? []).map(([bien, gasto, fila = bien]) => ({ bien, gasto, anios: VIDAS_REFERENCIA.find(([b]) => b === fila)![1] }));

// La lista «Categoría» sale en grupos según la cuenta del activo; lo que no cae en ninguno va en «Otras».
const GRUPOS_CATEGORIA: [prefijo: string, grupo: string][] = [["12301", "Terrenos"], ["12302", "Edificaciones"], ["12303", "Obras complementarias y en curso"],
  ["12308", "Bienes de uso y otros activos fijos"], ["125", "Intangibles"]];
export function enGrupos<T extends { cuenta_activo: string | null }>(categorias: T[]): { grupo: string; categorias: T[] }[] {
  const de = (c: T) => GRUPOS_CATEGORIA.find(([p]) => c.cuenta_activo?.startsWith(p))?.[1] ?? "Otras";
  return [...GRUPOS_CATEGORIA.map(([, g]) => g), "Otras"].map((grupo) => ({ grupo, categorias: categorias.filter((c) => de(c) === grupo) })).filter((g) => g.categorias.length > 0);
}
// Las categorías que mezclan bienes preguntan cuál es, para proponer sus años. Lo que no está en la tabla se escribe a mano.
const MIXTAS = ["1230301", "1230302", "1230804", "1230806"];
export const bienesQueSePreguntan = (cuenta: string | null | undefined) => (cuenta && MIXTAS.includes(cuenta) ? bienesDe(cuenta) : []);
