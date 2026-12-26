// «El día del sindicato» (public.resumen_dia): tipos y lo poco que la pantalla decide. Las cifras vienen hechas de la base.
import { aCentavos, formatearMonto } from "./dinero.ts";
import { rutaRecibo } from "./libros.ts";

type PorCaja = { general: number; ahorro: number; total: number };
export type Grupo = "cobros" | "ahorro" | "mueve" | "anulacion";
export type Fila = PorCaja & { grupo: Grupo; texto: string; operacion_id?: string; caja_id?: string };
export type MonedaDia = { moneda: "BOB" | "USD"; inicial: PorCaja; final: PorCaja; bancos: number; ahorro: number; filas: Fila[] };
export type Dia = {
  fecha: string; hoy: string; cerrado: boolean; movimiento: boolean; monedas: MonedaDia[];
  libros: { ingresos: number; costos: number; gastos: number; excedente: number; excedente_mes: number; ingresos_sin_caja: number; gastos_sin_caja: number };
  sin_asiento: number; anuladas: number; descuadres: { nombre: string; moneda: string; saldo: number; libros: number }[];
};

export const GRUPOS: Record<Grupo, string> = { cobros: "Cobros y pagos", ahorro: "Ahorro de los socios", mueve: "Dinero que cambia de lugar", anulacion: "Anulaciones" };

export const importe = (n: number) => formatearMonto(aCentavos(Number(n)));
export const conSigno = (n: number) => (aCentavos(Number(n)) > 0 ? `+${importe(n)}` : importe(n));

export const rutaCajaDia = (fecha: string, caja?: string) => `/caja?${new URLSearchParams({ fecha, ...(caja && { caja }) })}`;
export const rutaDiarioDia = (fecha: string) => `/contabilidad?desde=${fecha}&hasta=${fecha}`;
// Un solo recibo abre su asiento; varios de una misma caja, la caja de ese día; el resto, el libro del día.
export const rutaFila = (f: Pick<Fila, "operacion_id" | "caja_id">, fecha: string) =>
  f.operacion_id ? rutaRecibo(f.operacion_id) : f.caja_id ? rutaCajaDia(fecha, f.caja_id) : rutaDiarioDia(fecha);
