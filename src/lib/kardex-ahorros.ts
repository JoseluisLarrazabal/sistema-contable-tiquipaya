// Kardex de ahorros (/ahorros/kardex): filtros de la URL y el estado de cada fila. Los importes los calcula la base (kardex_ahorros).
import { aCentavos } from "./dinero.ts";
import { fechaReal } from "./fechas.ts";
import { validarPeriodo } from "./reportes.ts";

// Los dos filtros incluyen las filas devueltas en parte: tienen devoluciones y saldo.
export const ESTADOS_AHORRO = { por_devolver: "Con saldo por devolver", devuelto: "Con devoluciones" } as const;
export type EstadoAhorro = keyof typeof ESTADOS_AHORRO;

export type FilaAhorro = {
  persona_id: string; codigo: string; persona: string; vehiculo_id: string | null; placa: string | null; movil: string | null; linea: string | null;
  moneda: "BOB" | "USD"; ahorrado: number; devuelto: number; saldo: number;
  devoluciones: { operacion_id: string; serie: string; numero: number; fecha: string; importe: number }[];
};
export type KardexAhorros = { filas: FilaAhorro[]; totales: { moneda: "BOB" | "USD"; cantidad: number; ahorrado: number; devuelto: number; saldo: number }[] };

// Por omisión, del 1 de enero del año en curso a hoy.
export function leerFiltrosAhorro(q: Record<string, string | string[] | undefined>, hoy: string) {
  const uno = (k: string) => (typeof q[k] === "string" && q[k] !== "" ? (q[k] as string) : undefined);
  const estado = uno("estado"), pedido = { desde: uno("desde"), hasta: uno("hasta") };
  const hasta = pedido.hasta ?? hoy;
  const desde = pedido.desde ?? `${(fechaReal(hasta) ? hasta : hoy).slice(0, 4)}-01-01`;
  // Sin tope de días: el ahorro de una campaña puede venir de años atrás.
  const periodo = validarPeriodo(desde, hasta, hoy, Infinity);
  return {
    ...(periodo.ok ? { desde: periodo.desde, hasta: periodo.hasta } : { desde: `${hoy.slice(0, 4)}-01-01`, hasta: hoy }),
    estado: estado && Object.hasOwn(ESTADOS_AHORRO, estado) ? (estado as EstadoAhorro) : undefined,
    persona: uno("persona"),
    error: periodo.ok ? "" : `${periodo.mensaje} Se muestra desde el 1 de enero hasta hoy.`,
  };
}

// Devuelto en parte: tiene devoluciones en el periodo y todavía le queda saldo.
export const estadoDeAhorro = ({ saldo, devuelto }: Pick<FilaAhorro, "saldo" | "devuelto">) =>
  Number(saldo) > 0 ? (Number(devuelto) > 0 ? "Devuelto en parte" : "Por devolver") : Number(devuelto) > 0 ? "Devuelto" : "Sin saldo";

// El kardex de un socio: sus filas y sus totales, sumados en centavos y en el orden de la base (bolivianos y después dólares).
export function soloSocio(k: KardexAhorros, persona: string): KardexAhorros {
  const filas = k.filas.filter((f) => f.persona_id === persona);
  const totales = (["BOB", "USD"] as const).flatMap((moneda) => {
    const de = filas.filter((f) => f.moneda === moneda);
    const s = (x: "ahorrado" | "devuelto" | "saldo") => de.reduce((a, f) => a + aCentavos(Number(f[x])), 0) / 100;
    return de.length ? [{ moneda, cantidad: de.length, ahorrado: s("ahorrado"), devuelto: s("devuelto"), saldo: s("saldo") }] : [];
  });
  return { filas, totales };
}
