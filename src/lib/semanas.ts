export type Semana = { lunes: string; gestion: number; semana: number; actual: boolean; recibo: string | null; pagada_el: string | null };

export const estaPagada = (s: Semana) => s.recibo !== null;

// El servidor solo devuelve las semanas cobrables (hasta la siguiente a la actual), así que lo no pagado es seleccionable.
// Con el vehículo de baja o sin titular nada lo es.
// limite: la última gestión que se puede vender (una nivelación o unos datos por cargar bloquean las posteriores); null = sin límite.
export const seleccionable = (s: Semana, puedeCobrar: boolean, limite: number | null = null) => puedeCobrar && !estaPagada(s) && (limite === null || s.gestion <= limite);

export function seleccionInicial(semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  const a = semanas.find((s) => s.actual);
  return a && seleccionable(a, puedeCobrar, limite) ? new Set([a.lunes]) : new Set();
}

// Alterna una semana; una no seleccionable no cambia nada.
export function alternar(sel: Set<string>, s: Semana, puedeCobrar: boolean, limite: number | null = null): Set<string> {
  if (!seleccionable(s, puedeCobrar, limite)) return sel;
  const n = new Set(sel);
  if (!n.delete(s.lunes)) n.add(s.lunes);
  return n;
}

// P: marca todas las pendientes hasta la semana actual (la siguiente no se marca sola: se cobra por adelantado a propósito).
export function marcarPendientes(semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  // Sin semana actual (días entre dos gestiones) el tope es el último lunes de la gestión que terminó: la menor de la lista.
  const g0 = Math.min(...semanas.map((s) => s.gestion));
  const act = semanas.find((s) => s.actual)?.lunes ?? semanas.filter((s) => s.gestion === g0).reduce((m, s) => (s.lunes > m ? s.lunes : m), "");
  return new Set(semanas.filter((s) => seleccionable(s, puedeCobrar, limite) && s.lunes <= act).map((s) => s.lunes));
}

export type Entrada = { efectivoTexto: string; efectivo: number | null; total: number; nSemanas: number; ahorroValido: boolean; puedeCobrar: boolean };

// Qué hace Enter o el botón. Con el efectivo vacío NO cobra: pide el monto (corrección del CTO a la maqueta).
export function intentoCobro(e: Entrada): "cobrar" | "pedir_efectivo" | "efectivo_invalido" | "insuficiente" | "ahorro_invalido" | "nada" {
  if (!e.puedeCobrar || e.nSemanas === 0) return "nada";
  if (!e.ahorroValido) return "ahorro_invalido";
  if (e.efectivoTexto.trim() === "") return "pedir_efectivo";
  if (e.efectivo === null) return "efectivo_invalido";
  return e.efectivo >= e.total ? "cobrar" : "insuficiente";
}
