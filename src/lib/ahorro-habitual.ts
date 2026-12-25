// Ahorro habitual en Cobrar (AHO-06). Importes en centavos.
import { formatearFecha } from "./buscar.ts";
import { formatearBs } from "./dinero.ts";

// Lo que cobro_vehiculo dice del titular. inicio: las semanas cuentan desde ese lunes; desde: el mismo día, si todavía no llegó.
// puede: quien cobra puede registrar ahorro. otro: tiene otro vehículo de hoja de ruta.
export type Habitual = { persona: string; importe: number | null; inicio: string; desde: string | null; puede: boolean; otro: boolean };

// Las semanas marcadas que cuentan: las de un lunes desde el inicio del ahorro. Antes de empezar no se propone nada y «guardar como habitual»
// reparte entre todas las marcadas.
export function semanasDeAhorro(lunes: string[], h: Habitual): number {
  return h.desde ? lunes.length : lunes.filter((l) => l >= h.inicio).length;
}

export const habitualPropuesto = (h: Habitual | null) => (h && !h.desde && h.puede ? h.importe : null);

// La ayuda del campo. manual: null si no se tocó (lo que se ve es lo propuesto y se dice cuántas semanas contó).
export function ayudaAhorro(h: Habitual | null, manual: string | null, lunes: string[]): string {
  const partes: string[] = [];
  if (!h?.importe) partes.push("Voluntario.");
  else partes.push(`Ahorro habitual: ${formatearBs(h.importe)} por semana.`);
  if (h?.desde) partes.push(`El ahorro empieza el ${formatearFecha(h.desde)}.`);
  else if (h?.importe && !h.puede) partes.push("No se propone porque no puedes registrar ahorro aquí (caja o permiso): pídelo a Contabilidad.");
  else if (h?.importe && manual === null && lunes.length > 0) {
    const n = semanasDeAhorro(lunes, h);
    const cuenta = n === lunes.length ? `${n} ${n === 1 ? "semana" : "semanas"}` : `${n} de ${lunes.length} semanas`;
    partes.push(n === 0 ? `No se propone: lo marcado es anterior al ${formatearFecha(h.inicio)}.`
      : `${cuenta} × ${formatearBs(h.importe)}${n < lunes.length ? ` (cuentan desde el ${formatearFecha(h.inicio)})` : ""}.`);
  }
  if (h?.otro) partes.push("Tiene otro vehículo: revisa si ya ahorró esta semana.");
  partes.push("Vacío o 0: sin recibo de ahorro.");
  return partes.join(" ");
}

// Como se escribe en el campo: sin separador de miles, que parsearMonto no admite.
export const textoAhorro = (centavos: number) => (centavos % 100 ? (centavos / 100).toFixed(2).replace(".", ",") : String(centavos / 100));

// Lo que muestra el campo «Ahorro», que es lo único que se cobra. manual: lo escrito a mano para este cobro (null = no se tocó); manda aunque
// cambien las semanas, también vacío. Sin tocar, semanas × habitual. ofrece = false (sin campo a la vista): nada.
export function campoAhorro(ofrece: boolean, manual: string | null, habitual: number | null, semanas: number): string {
  if (!ofrece) return "";
  return manual ?? (habitual && semanas > 0 ? textoAhorro(habitual * semanas) : "");
}

// Lo que quedaría como habitual si se guarda lo que hay en el campo para esas semanas; null si no se reparte en partes iguales.
export function porSemana(centavos: number, semanas: number): number | null {
  return semanas > 0 && centavos % semanas === 0 && centavos / semanas >= 10 ? centavos / semanas : null;
}
