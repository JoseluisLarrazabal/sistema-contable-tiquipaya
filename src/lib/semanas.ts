// atrasada: hoja de ruta de una semana ya transcurrida; se cobra sin hoja, con la tarifa de nivelación.
// exigida: ya transcurrida de la gestión en curso de quien vuelve sin haber comprado nada el año anterior; va en el cobro y no se puede quitar.
// adelantada: camioneta, semana que todavía no empezó.
export type Semana = { lunes: string; gestion: number; semana: number; actual: boolean; recibo: string | null; pagada_el: string | null; exigida?: boolean; atrasada?: boolean; adelantada?: boolean };

export const estaPagada = (s: Semana) => s.recibo !== null;

export type SemanaRef = { gestion: number; semana: number };

// «49, 50, 51 y 52». El año sale por grupo cuando hay más de una gestión o la única no es `base` (sin base, siempre): «51 y 52 de 2026 · 1 de 2027».
export function listaSemanas(items: SemanaRef[], base?: number): string {
  const porGestion = new Map<number, number[]>();
  for (const s of items) porGestion.set(s.gestion, [...(porGestion.get(s.gestion) ?? []), s.semana]);
  return [...porGestion].map(([g, n]) => {
    const partes: string[] = [];
    for (let i = 0; i < n.length; ) {
      let j = i;
      while (n[j + 1] === n[j] + 1) j++;
      partes.push(...(j - i >= 4 ? [`${n[i]} a ${n[j]}`] : n.slice(i, j + 1).map(String))); // cinco o más seguidas: «1 a 51»
      i = j + 1;
    }
    const lista = partes.length > 1 ? `${partes.slice(0, -1).join(", ")} y ${partes[partes.length - 1]}` : partes[0];
    return porGestion.size > 1 || g !== base ? `${lista} de ${g}` : lista;
  }).join(" · ");
}

// El servidor solo devuelve las semanas cobrables (hasta la siguiente a la actual; la camioneta, además, las de su gestión hasta fin del mes
// siguiente sin pasar de año), así que lo no pagado es seleccionable.
// Con el vehículo de baja o sin titular nada lo es.
// limite: la última gestión que se puede vender (una nivelación o unos datos por cargar bloquean las posteriores); null = sin límite.
export const seleccionable = (s: Semana, puedeCobrar: boolean, limite: number | null = null) => puedeCobrar && !estaPagada(s) && (limite === null || s.gestion <= limite);

export function seleccionInicial(semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  const a = semanas.find((s) => s.actual);
  return a && seleccionable(a, puedeCobrar, limite) ? new Set([a.lunes]) : new Set();
}

// Lo que se cobra: lo elegido más las exigidas que hoy se pueden vender.
export function conExigidas(sel: Set<string>, semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  return new Set([...sel, ...semanas.filter((s) => s.exigida && seleccionable(s, puedeCobrar, limite)).map((s) => s.lunes)]);
}

// Alterna una semana; una no seleccionable o exigida no cambia nada.
export function alternar(sel: Set<string>, s: Semana, puedeCobrar: boolean, limite: number | null = null): Set<string> {
  if (s.exigida || !seleccionable(s, puedeCobrar, limite)) return sel;
  const n = new Set(sel);
  if (!n.delete(s.lunes)) n.add(s.lunes);
  return n;
}

// P: suma a lo marcado las pendientes hasta la semana actual (la siguiente no se marca sola: se cobra por adelantado a propósito).
export function marcarPendientes(sel: Set<string>, semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  // Sin semana actual (días entre dos gestiones) el tope es el último lunes de la gestión que terminó: la menor de la lista.
  const g0 = Math.min(...semanas.map((s) => s.gestion));
  const act = semanas.find((s) => s.actual)?.lunes ?? semanas.filter((s) => s.gestion === g0).reduce((m, s) => (s.lunes > m ? s.lunes : m), "");
  return new Set([...sel, ...semanas.filter((s) => seleccionable(s, puedeCobrar, limite) && s.lunes <= act).map((s) => s.lunes)]);
}

// El mes de la camioneta: de la actual en adelante, las semanas sin pagar y sin marcar cuyo lunes cae en el mes de la primera de ellas; las
// que faltan marcar de ese mes. Las atrasadas no (está P).
export function semanasDelMes(sel: Set<string>, semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Semana[] {
  const libres = semanas.filter((s) => (s.actual || s.adelantada) && !sel.has(s.lunes) && seleccionable(s, puedeCobrar, limite));
  return libres.filter((s) => s.lunes.slice(0, 7) === libres[0].lunes.slice(0, 7));
}

// «Marcar enero (4 semanas)», con el mes de esas semanas.
export function textoDelMes(mes: Semana[]): string {
  const nombre = new Intl.DateTimeFormat("es-BO", { month: "long", timeZone: "UTC" }).format(new Date(mes[0].lunes));
  return `Marcar ${nombre} (${mes.length} ${mes.length === 1 ? "semana" : "semanas"})`;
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
