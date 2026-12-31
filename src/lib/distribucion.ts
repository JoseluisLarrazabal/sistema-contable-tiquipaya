import { centavos, reglaEn, repartoDe, sentidoDe, type Concepto, type Regla } from "./conceptos.ts";
import { formatearBs } from "./dinero.ts";

// CFG-02: a qué fondo va cada concepto. La base manda (guardar_distribucion); esto arma la tabla y avisa antes de enviar.
export type CambioFondo = { concepto: string; vigente_desde: string; fondo: string | null };

// Fuera de la lista: ahorros, traspasos, saldos iniciales, cobros o pagos de deudas y la compra de activos, que no van a un fondo. Si alguno ya tiene uno, se lista para quitárselo.
export const llevaFondo = (c: Pick<Concepto, "naturaleza" | "fondo" | "serie" | "uso">) =>
  c.fondo !== null || !(["ahorro", "traspaso", "cobro_cxc"].includes(c.naturaleza) || ["AP", "AJ"].includes(c.serie) || !!c.uso?.startsWith("deuda_") || c.uso === "activo_compra");

// Lo que pasa con el fondo en una fecha, hoy o después. `cambios` y `reglas` son los de este concepto.
export function destinoEn(c: Pick<Concepto, "naturaleza" | "importe_libre" | "fondo">, reglas: Regla[], cambios: CambioFondo[], hoy: string, fecha: string): string {
  const r = reglaEn(reglas, c.naturaleza, fecha);
  const rep = r && repartoDe(r);
  if (rep) return rep.map((x) => `${x.fondo} ${formatearBs(centavos(x.importe))}`).join(" · ");
  // El asiento no lleva fondo aunque el concepto tenga uno. El traspaso que tiene uno sale con él: está en la lista para quitárselo.
  const traspaso = c.naturaleza === "traspaso";
  if (r && !traspaso && !r.lineas.some((l) => l.con_fondo)) return "Sin fondo";
  const ultimo = cambios.filter((x) => x.vigente_desde > hoy && x.vigente_desde <= fecha).sort((a, b) => b.vigente_desde.localeCompare(a.vigente_desde))[0];
  const fondo = ultimo ? ultimo.fondo : c.fondo;
  return fondo ?? (c.importe_libre && c.naturaleza !== "egreso" && !traspaso ? "Se elige al registrar" : "Sin fondo");
}

// Fechas futuras en las que ya hay algo programado para el concepto (su fondo o su regla), de la primera a la última.
export function programados(c: Pick<Concepto, "naturaleza">, reglas: Regla[], cambios: CambioFondo[], hoy: string): string[] {
  const deReglas = reglas.filter((r) => r.sentido === sentidoDe(c.naturaleza)).map((r) => r.desde);
  return [...new Set([...deReglas, ...cambios.map((x) => x.vigente_desde)])].filter((d) => d > hoy).sort();
}

export type FilaDistribucion = {
  codigo: string; nombre: string; activo: boolean; libre: boolean; precio: number | null; destino: string; proximo: { desde: string; destino: string } | null;
  programados: string[]; precios: { vigente_desde: string; precio: number }[];
};
export function filaDe(c: Concepto, reglas: Regla[], cambios: CambioFondo[], precios: FilaDistribucion["precios"], hoy: string): FilaDistribucion {
  const destino = destinoEn(c, reglas, cambios, hoy, hoy);
  const fechas = programados(c, reglas, cambios, hoy);
  const desde = fechas.find((d) => destinoEn(c, reglas, cambios, hoy, d) !== destino);
  return {
    codigo: c.codigo, nombre: c.nombre, activo: c.activo, libre: c.importe_libre, precio: c.importe_libre || c.precio_vigente === null ? null : centavos(c.precio_vigente), destino,
    proximo: desde ? { desde, destino: destinoEn(c, reglas, cambios, hoy, desde) } : null, programados: fechas, precios: c.importe_libre ? [] : precios,
  };
}
export const textoPrecio = (f: FilaDistribucion) => (f.libre ? "Libre" : f.precio === null ? "Sin precio" : formatearBs(f.precio));
