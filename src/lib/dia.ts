// «El día del sindicato» (public.resumen_dia): tipos y lo poco que la pantalla decide. Las cifras vienen hechas de la base.
import { aCentavos, formatearMonto } from "./dinero.ts";
import { rutaRecibo } from "./libros.ts";

type PorCaja = { general: number; ahorro: number; total: number };
export type Grupo = "cobros" | "ahorro" | "mueve" | "anulacion";
// concepto: el renglón es un concepto de cobro o de pago, y su texto es el nombre.
export type Fila = PorCaja & { grupo: Grupo; texto: string; concepto?: boolean; operacion_id?: string; caja_id?: string };
export type MonedaDia = { moneda: "BOB" | "USD"; inicial: PorCaja; final: PorCaja; bancos: number; ahorro: number; filas: Fila[] };
export type Dia = {
  desde: string; fecha: string; hoy: string; cerrado: boolean; cierra: boolean; movimiento: boolean; monedas: MonedaDia[];
  libros: { ingresos: number; costos: number; gastos: number; excedente: number; excedente_mes: number; ingresos_sin_caja: number; gastos_sin_caja: number };
  sin_asiento: number; anuladas: number; descuadres: { nombre: string; moneda: string; saldo: number; libros: number; extraordinario?: boolean }[];
};

export const GRUPOS: Record<Grupo, string> = { cobros: "Cobros y pagos", ahorro: "Ahorro de los socios", mueve: "Dinero que cambia de lugar", anulacion: "Anulaciones" };

export const importe = (n: number) => formatearMonto(aCentavos(Number(n)));
export const conSigno = (n: number) => (aCentavos(Number(n)) > 0 ? `+${importe(n)}` : importe(n));

// `fecha` es el último día; con `desde` anterior, el enlace lleva el rango.
export const rutaCajaDia = (fecha: string, caja?: string, desde = fecha) =>
  `/caja?${new URLSearchParams({ ...(desde === fecha ? {} : { desde }), fecha, ...(caja && { caja }) })}`;
export const rutaDiarioDia = (fecha: string, desde = fecha) => `/contabilidad?desde=${desde}&hasta=${fecha}`;
// Cuando el mismo concepto tiene cobro y pago en el día, cada renglón dice cuál es.
export function rotulo(f: Fila, filas: Fila[]) {
  if (!filas.some((x) => x !== f && x.grupo === f.grupo && x.texto === f.texto)) return f.texto;
  const entra = Number(f.total) > 0;
  return `${f.texto} (${f.concepto ? (entra ? "cobro" : "pago") : entra ? "sobrante" : "faltante"})`;
}

// Un solo recibo abre su asiento; varios de una misma caja, la caja de ese día; un concepto repartido en varias, el Diario del día buscando su
// nombre; el resto, el Diario del día.
export const rutaFila = (f: Pick<Fila, "texto" | "total" | "concepto" | "operacion_id" | "caja_id">, fecha: string, desde = fecha) =>
  f.operacion_id ? rutaRecibo(f.operacion_id)
    : f.caja_id ? rutaCajaDia(fecha, f.caja_id, desde)
    : f.concepto ? `${rutaDiarioDia(fecha, desde)}&${new URLSearchParams({ tipo: Number(f.total) > 0 ? "ingreso" : "egreso", buscar: f.texto })}`
    : rutaDiarioDia(fecha, desde);
