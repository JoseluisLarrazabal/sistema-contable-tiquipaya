// Depreciación y reporte de activos fijos: formas que devuelve la base, los meses que se pueden depreciar y la hoja de Excel.
import { aCentavos } from "./dinero.ts";
import { formatearFecha } from "./buscar.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";
import { sumarDias } from "./reportes.ts";

export type Previa = { activo_id: string; codigo: string; nombre: string; categoria: string; costo: number; acumulada: number; meses: number; importe: number; falta: "cuentas" | "fondo" | null; sin_compra: boolean };
export type Depreciacion = { id: string; hasta: string; activos: number; total: number; asiento_id: string; asiento_numero: number; creado: string; por: string | null; anulada_motivo: string | null };
export type ActivoReporte = { codigo: string; nombre: string; categoria: string; vida: number | null; fecha_compra: string; ubicacion: string | null; responsable: string | null; costo: number; acumulada: number };
export type Reporte = { fecha: string; activos: ActivoReporte[]; cuadre: { cuenta: string; nombre: string | null; registro: number; libros: number }[] };
export type Configuracion = {
  ganancia: string | null; perdida: string | null; cuentas: { codigo: string; nombre: string; para: "activo" | "acumulada" | "ingreso" | "gasto" }[];
  fondos: { codigo: string; nombre: string; cerrado: boolean }[]; recibos: { id: string; recibo: string; fecha: string; importe: number }[];
};
type Historial = { cuando: string; quien: string | null; motivo: string | null; campos: { campo: string; antes: string | null; despues: string | null }[] }[];
export type Ficha = { cambios: Historial; depreciaciones: { hasta: string; meses: number; importe: number; asiento_id: string; asiento: number }[] };

export const CAMPOS: Record<string, string> = {
  nombre: "Nombre", ubicacion: "Ubicación", responsable: "Responsable", estado: "Estado", categoria: "Categoría", fecha_compra: "Fecha de compra", costo: "Costo",
  dep_inicial: "Ya depreciado", dep_inicial_hasta: "Depreciado hasta", baja_fecha: "Fecha de baja",
};

// Los últimos días de mes que ya pasaron (o que son hoy), del más reciente al más viejo.
export function mesesTerminados(hoy: string, cuantos = 24): string[] {
  const r: string[] = [];
  for (let d = sumarDias(hoy, 1); r.length < cuantos; d = r[r.length - 1]) r.push(sumarDias(`${d.slice(0, 7)}-01`, -1));
  return r;
}

export function totales(filas: { costo: number; acumulada: number }[]) {
  const costo = filas.reduce((s, a) => s + aCentavos(a.costo), 0), acumulada = filas.reduce((s, a) => s + aCentavos(a.acumulada), 0);
  return { costo, acumulada, neto: costo - acumulada };
}
export const porCategoria = (r: Reporte) => [...new Set(r.activos.map((a) => a.categoria))].map((nombre) => ({ nombre, filas: r.activos.filter((a) => a.categoria === nombre) }));

export function hojaActivos(r: Reporte, org: string): HojaExcel {
  const v = texto(""), n = (c: number) => num(c / 100, undefined, true);
  const total = (t: string, filas: ActivoReporte[]) => { const s = totales(filas); return [v, texto(t, true), v, v, v, v, n(s.costo), n(s.acumulada), n(s.neto)]; };
  return {
    nombre: "Activos fijos", horizontal: true, anchos: [12, 36, 12, 10, 24, 24, 16, 16, 16], filas: [
      [texto(org)], [texto(`Activos fijos y depreciación al ${formatearFecha(r.fecha)}`, true)], [],
      ["Código", "Activo", "Compra", "Vida (años)", "Ubicación", "Responsable", "Costo Bs", "Dep. acumulada Bs", "Valor neto Bs"].map((h) => texto(h, true)),
      ...porCategoria(r).flatMap((g) => [
        [texto(g.nombre, true)],
        ...g.filas.map((a) => [texto(a.codigo), texto(a.nombre), fecha(a.fecha_compra), a.vida === null ? texto("No se deprecia") : num(a.vida, "0"), texto(a.ubicacion), texto(a.responsable),
          num(a.costo), num(a.acumulada), num((aCentavos(a.costo) - aCentavos(a.acumulada)) / 100)]),
        total(`Total ${g.nombre}`, g.filas),
      ]),
      total("Total general", r.activos), [],
      [texto("Comparación con los libros", true)], ["Cuenta", "Nombre", "Este registro", "Libros", "Diferencia"].map((h) => texto(h, true)),
      ...r.cuadre.map((c) => [texto(c.cuenta), texto(c.nombre), num(c.registro), num(c.libros), num((aCentavos(c.registro) - aCentavos(c.libros)) / 100)]),
    ],
  };
}
