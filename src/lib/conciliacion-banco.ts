// Conciliación bancaria: formas que devuelve la base, el cuadro que compara los dos saldos y la hoja de Excel de una ya cerrada.
import { aCentavos, parsearMonto } from "./dinero.ts";
import { formatearFecha } from "./buscar.ts";
import { fecha, num, texto, type HojaExcel } from "./reportes-excel.ts";

// despues: su pareja (de cualquiera de los dos lados) tiene fecha posterior al corte; ya está explicado y no se clasifica.
export type Partida = { id: string; fecha: string; descripcion: string | null; importe: number; tipo: string | null; nota: string | null; numero?: string | null; comprobante?: string; boleta?: string | null; anula?: string | null };
type Lado = { fecha: string; importe: number };
export type Relacion = {
  id: string; automatico: boolean; nota: string | null; importe: number; cerrado: boolean;
  banco: (Lado & { descripcion: string })[]; libros: (Lado & { comprobante: string })[];
};
export type Cierre = { id: string; corte: string; version: number; saldo_libros: number; saldo_extracto: number; creado: string; por: string | null; reabierto: string | null; motivo: string | null };
type Saldos = { saldo_libros: number; total_banco: number; total_libros: number };
export type Estado = Saldos & {
  caja: { id: string; codigo: string; nombre: string; banco: string | null; moneda: "BOB" | "USD" }; corte: string; cerrado_hasta: string | null; libros_cambiaron: boolean;
  ultimo_extracto: string | null; saldo_banco: number | null; relacionados: number; banco: Partida[]; libros: Partida[]; grupos: Relacion[]; cierres: Cierre[];
};
export type Cerrada = Saldos & Omit<Cierre, "saldo_libros"> & {
  caja: { codigo: string; nombre: string; banco: string | null; moneda: "BOB" | "USD" }; desde: string | null; relacionados: number; banco: Partida[]; libros: Partida[];
  extracto: { fecha: string; descripcion: string; numero: string | null; importe: number; saldo: number | null }[];
};

export const TIPOS_BANCO: Record<string, string> = {
  comision: "Comisión sin registrar", interes: "Interés sin registrar", sin_identificar: "Depósito sin identificar", error_banco: "Error del banco", otro: "Otro",
};
export const TIPOS_LIBROS: Record<string, string> = { transito: "En tránsito: el banco todavía no lo registra", error_libro: "Error en los libros", otro: "Otro" };
export const nombreTipo = (lado: "banco" | "libros", tipo: string | null) =>
  tipo === "despues" ? "Se relacionó con un movimiento de fecha posterior" : tipo ? (lado === "banco" ? TIPOS_BANCO : TIPOS_LIBROS)[tipo] ?? tipo : "Falta explicar";
export const moneda = (m: "BOB" | "USD") => (m === "USD" ? "USD" : "Bs");

// Una cuenta sobregirada tiene saldo negativo. En centavos; null si no es un importe.
export function parsearSaldo(t: string): number | null {
  const s = t.trim(), n = parsearMonto(s.replace(/^-/, ""));
  return n !== null && s.startsWith("-") ? -n : n;
}

// Todo en centavos. Cada saldo se completa con lo que solo está en el otro lado; si no falta nada por explicar, quedan iguales.
export function cuadro(e: Saldos, saldoBanco: number) {
  const libros = aCentavos(e.saldo_libros) + aCentavos(e.total_banco), banco = aCentavos(saldoBanco) + aCentavos(e.total_libros);
  return { libros, banco, diferencia: banco - libros };
}

export function hojasConciliacion(c: Cerrada, org: string): HojaExcel[] {
  const k = cuadro(c, c.saldo_extracto), n = (x: number, negrita = false) => num(x / 100, undefined, negrita), v = texto("");
  const total = (t: string, x: number) => [texto(t, true), v, v, v, n(x, true)];
  const lista = (titulo: string, lado: "banco" | "libros") => [
    [], [texto(titulo, true)], ["Fecha", lado === "banco" ? "Nº de operación" : "Comprobante", "Descripción", "Qué es", "Importe"].map((h) => texto(h, true)),
    ...c[lado].map((p) => [fecha(p.fecha), texto(lado === "banco" ? p.numero : p.comprobante), texto(p.descripcion), texto([nombreTipo(lado, p.tipo), p.nota].filter(Boolean).join(". ")), num(p.importe)]),
    total("Total", aCentavos(lado === "banco" ? c.total_banco : c.total_libros)),
  ];
  return [
    { nombre: "Conciliación", horizontal: false, anchos: [44, 20, 44, 44, 16], filas: [
      [texto(org)], [texto(`Conciliación bancaria al ${formatearFecha(c.corte)}`, true)],
      [texto(`${c.caja.nombre}${c.caja.banco ? ` · ${c.caja.banco}` : ""} · En ${moneda(c.caja.moneda)} · Versión ${c.version}${c.reabierto ? ` · REABIERTA: ${c.motivo}` : ""}`)], [],
      total("Saldo según los libros", aCentavos(c.saldo_libros)), total("Más lo del banco que falta en los libros", aCentavos(c.total_banco)), total("Libros ajustado", k.libros), [],
      total("Saldo según el extracto", aCentavos(c.saldo_extracto)), total("Más lo de los libros que falta en el banco", aCentavos(c.total_libros)), total("Banco ajustado", k.banco), [],
      total("Diferencia", k.diferencia), ...lista("Está en el banco y no en los libros", "banco"), ...lista("Está en los libros y no en el banco", "libros"),
    ] },
    { nombre: "Extracto", horizontal: false, fijas: 1, anchos: [12, 50, 20, 16, 16], filas: [
      ["Fecha", "Descripción", "Nº de operación", "Importe", "Saldo del banco"].map((h) => texto(h, true)),
      ...c.extracto.map((m) => [fecha(m.fecha), texto(m.descripcion), texto(m.numero), num(m.importe), num(m.saldo)]),
    ] },
  ];
}
