// Ahorro habitual en Cobrar (AHO-06). Importes en centavos.
import { formatearFecha } from "./buscar.ts";
import { formatearBs } from "./dinero.ts";
import type { SemanaRef } from "./semanas.ts";

// Lo que cobro_vehiculo dice del titular. inicio: las semanas cuentan desde ese lunes; desde: el mismo día, si todavía no llegó.
// puede: quien cobra puede registrar ahorro. El importe es el de este vehículo. ahorradas: los lunes que ya tienen ahorro guardado.
// primera: la primera semana con ahorro guardado de lo que hoy tiene ahorrado.
export type Habitual = { persona: string; importe: number | null; inicio: string; desde: string | null; puede: boolean; ahorradas?: string[]; primera?: SemanaRef | null };

export const ahorraDesde = (s: SemanaRef) => `Ahorra desde la semana ${s.semana} de ${s.gestion}`;
// Fila de public.ahorro_desde.
export type PrimeraSemana = SemanaRef & { persona_id: string; vehiculo_id: string };

// Las semanas marcadas que cuentan: las de un lunes desde el inicio del ahorro, aunque se paguen antes de ese día (CTO, 25-dic-2026), y sin
// las que ya tienen ahorro guardado: no se propone dos veces.
export const semanasDeAhorro = (lunes: string[], h: Habitual) => lunes.filter((l) => l >= h.inicio && !h.ahorradas?.includes(l)).length;

export const habitualPropuesto = (h: Habitual | null) => (h?.puede ? h.importe : null);

// La ayuda del campo. manual: null si no se tocó (lo que se ve es lo propuesto y se dice cuántas semanas contó).
export function ayudaAhorro(h: Habitual | null, manual: string | null, lunes: string[], vacio = "Vacío o 0: sin recibo de ahorro."): string {
  const partes: string[] = [];
  if (!h?.importe) partes.push("Voluntario.");
  else partes.push(`Ahorro habitual: ${formatearBs(h.importe)} por semana.`);
  if (h?.primera) partes.push(`${ahorraDesde(h.primera)}.`);
  // con una primera semana ya guardada, decir además desde cuándo cuenta se contradice
  if (h?.desde && !h.primera) partes.push(`El ahorro cuenta desde el ${formatearFecha(h.desde)}; se puede pagar antes.`);
  const ya = h ? lunes.filter((l) => l >= h.inicio && h.ahorradas?.includes(l)).length : 0;
  if (ya) partes.push(ya === 1 && lunes.length === 1 ? "Esa semana ya tiene ahorro guardado: no se propone." : `Ya hay ahorro guardado de ${ya} de estas semanas: ${ya === 1 ? "no se propone" : "no se proponen"}.`);
  if (h?.importe && !h.puede) partes.push("No se propone porque no puedes registrar ahorro aquí (caja o permiso): pídelo a Contabilidad.");
  else if (h?.importe && manual === null && lunes.length > 0) {
    const n = semanasDeAhorro(lunes, h);
    const cuenta = n === lunes.length ? `${n} ${n === 1 ? "semana" : "semanas"}` : `${n} de ${lunes.length} semanas`;
    if (n > 0) partes.push(`${cuenta} × ${formatearBs(h.importe)}${lunes.some((l) => l < h.inicio) ? ` (cuentan desde el ${formatearFecha(h.inicio)})` : ""}.`);
    else if (!ya) partes.push(`No se propone: lo marcado es anterior al ${formatearFecha(h.inicio)}.`);
  }
  partes.push(vacio);
  return partes.join(" ");
}

// Como se escribe en el campo: sin separador de miles.
export const textoAhorro = (centavos: number) => (centavos % 100 ? (centavos / 100).toFixed(2).replace(".", ",") : String(centavos / 100));

// Lo que muestra el campo «Ahorro», que es lo único que se cobra. manual: lo escrito a mano para este cobro (null = no se tocó); manda aunque
// cambien las semanas, también vacío. Sin tocar, semanas × habitual. ofrece = false (sin campo a la vista): nada.
export function campoAhorro(ofrece: boolean, manual: string | null, habitual: number | null, semanas: number): string {
  if (!ofrece) return "";
  return manual ?? (habitual && semanas > 0 ? textoAhorro(habitual * semanas) : "");
}

// Con dos campos, el habitual que se puede guardar sale del que se escribió a mano (el de la semana actual si se tocaron los dos, o ninguno);
// con uno solo en cero, del otro. Devuelve true si es el de las atrasadas.
export const habitualDeAtrasadas = (actual: number, nivelado: number, manualActual: string | null, manualNivelado: string | null) =>
  nivelado > 0 && (actual <= 0 || (manualNivelado !== null && manualActual === null));

// Lo que quedaría como habitual si se guarda lo que hay en el campo para esas semanas; null si no se reparte en partes iguales.
export function porSemana(centavos: number, semanas: number): number | null {
  return semanas > 0 && centavos % semanas === 0 && centavos / semanas >= 10 ? centavos / semanas : null;
}
