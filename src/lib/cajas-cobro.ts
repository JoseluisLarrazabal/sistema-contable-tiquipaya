import type { Moneda } from "./tesoreria-entrada.ts";

// Las cajas en las que cobra quien usa la pantalla (con el talonario, quien cobró el papel): public.cajas_cobro.
export type CajaCobro = { codigo: string; nombre: string; tipo: "ingresos" | "ahorro"; moneda: Moneda; habitual: boolean };

export const cajasDe = (cajas: CajaCobro[] | null | undefined, tipo: CajaCobro["tipo"], moneda: string) =>
  (cajas ?? []).filter((c) => c.tipo === tipo && c.moneda === moneda);

// La que se envía: la elegida si sigue siendo suya; si no, la habitual. "" sin lista: no se envía y la base usa la habitual.
export function cajaElegida(cajas: CajaCobro[] | null | undefined, tipo: CajaCobro["tipo"], moneda: string, elegida = ""): string {
  const suyas = cajasDe(cajas, tipo, moneda);
  return (suyas.find((c) => c.codigo === elegida) ?? suyas.find((c) => c.habitual) ?? suyas[0])?.codigo ?? "";
}

// En los datos que viajan a la base, que es quien comprueba la caja.
export const conCaja = (caja: unknown): { caja?: string } => (typeof caja === "string" && caja ? { caja: caja.slice(0, 40) } : {});
