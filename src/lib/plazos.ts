import { formatearFecha } from "./buscar.ts";

// Lo que devuelve avisos_plazo. dias: los que faltan para el límite, contando que ese día todavía vale (0 = es hoy).
export type Plazos = {
  ahorro: { limite: string; cerrado: boolean; dias: number; reabre: string } | null; // null: la regla rige desde la gestión 2027
  canaston: { gestion: number; limite: string; dias: number } | null; // solo en los últimos 30 días
};

export const faltanDias = (n: number) => (n === 0 ? "es hoy" : n === 1 ? "falta 1 día" : `faltan ${n} días`);

// Avisos para la contadora y la auxiliar: ahorro desde 15 días antes, Canastón desde 30 (SIS-152). Quedan a la vista hasta el último día:
// un aviso de un solo día se pierde si cae en domingo.
export function avisosDePlazo(p: Plazos): string[] {
  return [
    ...(p.ahorro && !p.ahorro.cerrado && p.ahorro.dias <= 15 ? [`La recepción de ahorros termina el ${formatearFecha(p.ahorro.limite)}: ${faltanDias(p.ahorro.dias)}.`] : []),
    ...(p.canaston ? [`El plazo del Canastón ${p.canaston.gestion} termina el ${formatearFecha(p.canaston.limite)}: ${faltanDias(p.canaston.dias)}.`] : []),
  ];
}

export const ahorroCerrado = (a: NonNullable<Plazos["ahorro"]>) => `La recepción de ahorros terminó el ${formatearFecha(a.limite)} y se reanuda el ${formatearFecha(a.reabre)}.`;
