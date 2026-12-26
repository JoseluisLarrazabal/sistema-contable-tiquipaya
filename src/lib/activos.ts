// Depreciación y reporte de activos fijos: formas que devuelve la base, los meses que se pueden depreciar y la hoja de Excel.
import { aCentavos } from "./dinero.ts";
import { formatearFecha } from "./buscar.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { sumarDias } from "./reportes.ts";

export type Previa = { activo_id: string; codigo: string; nombre: string; categoria: string; costo: number; acumulada: number; meses: number; importe: number; falta: "cuentas" | "fondo" | "vida" | null; sin_compra: boolean };
export type Depreciacion = { id: string; hasta: string; activos: number; total: number; asiento_id: string; asiento_numero: number; creado: string; por: string | null; anulada_motivo: string | null };
export type ActivoReporte = { codigo: string; nombre: string; categoria: string; vida: number | null; deprecia: boolean; fecha_compra: string; ubicacion: string | null; responsable: string | null; costo: number; residual: number; periodo: number; acumulada: number };
// «periodo_bajas»: lo depreciado en el año por activos ya dados de baja. Una fila del cuadre sin cuenta no tiene libros con qué compararse.
export type Reporte = { fecha: string; activos: ActivoReporte[]; periodo_bajas: number; cuadre: { cuenta: string | null; nombre: string | null; registro: number; libros: number | null }[] };
export type Configuracion = {
  ganancia: string | null; perdida: string | null; cuentas: { codigo: string; nombre: string; para: "activo" | "acumulada" | "ingreso" | "gasto" }[];
  fondos: { codigo: string; nombre: string; cerrado: boolean }[]; recibos: { id: string; recibo: string; fecha: string; importe: number }[];
};
type Historial = { cuando: string; quien: string | null; motivo: string | null; campos: { campo: string; antes: string | null; despues: string | null }[] }[];
export type Ficha = { cambios: Historial; depreciaciones: { hasta: string; meses: number; importe: number; asiento_id: string; asiento: number }[] };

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

export function totales(filas: { costo: number; acumulada: number; periodo?: number }[]) {
  const costo = filas.reduce((s, a) => s + aCentavos(a.costo), 0), acumulada = filas.reduce((s, a) => s + aCentavos(a.acumulada), 0);
  const periodo = filas.reduce((s, a) => s + aCentavos(a.periodo ?? 0), 0);
  return { costo, periodo, acumulada, neto: costo - acumulada };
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
  const total = (t: string, s: ReturnType<typeof totales>) => [v, texto(t, true), v, v, v, v, n(s.costo), v, n(s.periodo), n(s.acumulada), n(s.neto)];
  return {
    nombre: "Activos fijos", horizontal: true, anchos: [12, 36, 12, 10, 24, 24, 16, 16, 16, 16, 16], filas: [
      [texto(org)], [texto(`Activos fijos y depreciación al ${formatearFecha(r.fecha)}`, true)], [],
      ["Código", "Activo", "Compra", "Vida (años)", "Ubicación", "Responsable", "Costo Bs", "Valor residual Bs", "Dep. del año Bs", "Dep. acumulada Bs", "Valor neto Bs"].map((h) => texto(h, true)),
      ...porCategoria(r).flatMap((g) => [
        [texto(g.nombre, true)],
        ...g.filas.map((a) => [texto(a.codigo), texto(a.nombre), fecha(a.fecha_compra), a.vida === null ? texto(a.deprecia ? "Falta" : "No se deprecia") : num(a.vida, "0"), texto(a.ubicacion), texto(a.responsable),
          num(a.costo), num(a.residual), num(a.periodo), num(a.acumulada), num((aCentavos(a.costo) - aCentavos(a.acumulada)) / 100)]),
        total(`Total ${g.nombre}`, totales(g.filas)),
      ]),
      ...(r.periodo_bajas ? [[v, texto(BAJAS), v, v, v, v, v, v, num(r.periodo_bajas)]] : []),
      total("Total general", totalGeneral(r)), [],
      [texto("Comparación con los libros", true)], ["Cuenta", "Nombre", "Este registro", "Libros", "Diferencia"].map((h) => texto(h, true)),
      ...r.cuadre.map((c) => [texto(c.cuenta ?? "Sin cuenta elegida"), texto(c.nombre), num(c.registro),
        ...(c.libros === null ? [v, v] : [num(c.libros), num((aCentavos(c.registro) - aCentavos(c.libros)) / 100)])]),
    ],
  };
}
