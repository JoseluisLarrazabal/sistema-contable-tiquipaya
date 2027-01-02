// atrasada: hoja de ruta de una semana ya transcurrida; se cobra sin hoja, con la tarifa de nivelación.
// exigida: ya transcurrida de la gestión en curso de quien vuelve sin haber comprado nada el año anterior; va en el cobro y no se puede quitar.
// adelantada: frecuencia, semana que todavía no empezó.
// debe: semana de frecuencia atrasada; se paga en orden. precio (centavos): solo las de una gestión pasada, que cobran el suyo.
// orden: semana de frecuencia en curso o futura sin pagar; no está atrasada, pero tampoco se salta.
// optativa: de una gestión pasada de un autorizado; la semana en curso no la arrastra.
// condonada: hoja de ruta que Contabilidad perdonó; no se cobra mientras siga así.
// bloqueada: de la semana actual en adelante de un socio bloqueado; no se le vende.
// previa: la cobró el sistema anterior; recibo y pagada_el (solo fecha) son los de allá.
export type Semana = { lunes: string; gestion: number; semana: number; actual: boolean; recibo: string | null; pagada_el: string | null; exigida?: boolean; atrasada?: boolean; adelantada?: boolean;
  debe?: boolean; orden?: boolean; precio?: number | null; optativa?: boolean; condonada?: boolean; bloqueada?: boolean; previa?: boolean };

// La gestión en curso de la lista: la de la primera semana que no viene de una gestión pasada.
export const gestionBase = (semanas: Semana[]) => (semanas.find((s) => s.precio === undefined) ?? semanas[0])?.gestion;

// Las frecuencias se pagan en orden: al marcar se suman las anteriores sin pagar; al quitar una salen también las posteriores.
function enOrden(antes: Set<string>, n: Set<string>, semanas: Semana[], limite: number | null): Set<string> {
  for (const s of semanas) {
    if (n.has(s.lunes) && !antes.has(s.lunes)) {
      for (const x of semanas) if ((x.debe || x.orden) && x.lunes < s.lunes && (!x.optativa || s.optativa) && seleccionable(x, true, limite)) n.add(x.lunes);
    }
    if ((s.debe || s.orden) && antes.has(s.lunes) && !n.has(s.lunes)) {
      for (const x of semanas) if (x.lunes > s.lunes && (!s.optativa || x.optativa)) n.delete(x.lunes);
    }
  }
  // La base acepta solo la gestión en curso, o las pasadas completas con ella: si quedan mezcladas a medias, manda lo último que se marcó
  // (una en curso completa las pasadas; una pasada, o quitar una, saca las de la gestión en curso).
  const pasadas = semanas.filter((x) => x.optativa && seleccionable(x, true, limite));
  const enCurso = semanas.filter((x) => !x.optativa && n.has(x.lunes));
  if (enCurso.length && pasadas.some((x) => n.has(x.lunes)) && !pasadas.every((x) => n.has(x.lunes))) {
    const completar = enCurso.some((x) => !antes.has(x.lunes));
    for (const x of completar ? pasadas : enCurso) if (completar) n.add(x.lunes); else n.delete(x.lunes);
  }
  return n;
}

export const PAGADA_ANTES = "Pagada en el sistema anterior";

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

// El servidor solo devuelve las semanas cobrables (hasta la siguiente a la actual; la frecuencia, además, todas las de su gestión, por
// adelantado) y, de una frecuencia, no las pasadas que no se deben: lo no pagado es seleccionable.
// Con el vehículo de baja o sin titular nada lo es.
// limite: la última gestión que se puede vender (una nivelación o unos datos por cargar bloquean las posteriores); null = sin límite.
export const seleccionable = (s: Semana, puedeCobrar: boolean, limite: number | null = null) => puedeCobrar && !estaPagada(s) && !s.condonada && !s.bloqueada && (limite === null || s.gestion <= limite);

export function seleccionInicial(semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  // Quien debe empieza por la más antigua.
  const a = semanas.find((s) => s.debe && !s.optativa && seleccionable(s, puedeCobrar, limite)) ?? semanas.find((s) => s.actual);
  return a && seleccionable(a, puedeCobrar, limite) ? new Set([a.lunes]) : new Set();
}

// Lo que se cobra: lo elegido más las exigidas que hoy se pueden vender.
export function conExigidas(sel: Set<string>, semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  return new Set([...sel, ...semanas.filter((s) => s.exigida && seleccionable(s, puedeCobrar, limite)).map((s) => s.lunes)]);
}

// Alterna una semana; una no seleccionable o exigida no cambia nada. Con la lista, respeta el orden de lo que se debe.
export function alternar(sel: Set<string>, s: Semana, puedeCobrar: boolean, limite: number | null = null, semanas: Semana[] = []): Set<string> {
  if (s.exigida || !seleccionable(s, puedeCobrar, limite)) return sel;
  const n = new Set(sel);
  if (!n.delete(s.lunes)) n.add(s.lunes);
  return enOrden(sel, n, semanas, limite);
}

// P: suma a lo marcado las pendientes hasta la semana actual (la siguiente no se marca sola: se cobra por adelantado a propósito).
export function marcarPendientes(sel: Set<string>, semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Set<string> {
  // Sin semana actual (días entre dos gestiones) el tope es el último lunes de la gestión que terminó: la menor de la lista.
  const g0 = Math.min(...semanas.map((s) => s.gestion));
  const act = semanas.find((s) => s.actual)?.lunes ?? semanas.filter((s) => s.gestion === g0).reduce((m, s) => (s.lunes > m ? s.lunes : m), "");
  return new Set([...sel, ...semanas.filter((s) => seleccionable(s, puedeCobrar, limite) && (s.debe || s.lunes <= act)).map((s) => s.lunes)]);
}

// El mes de una semana es el de su lunes, salvo la semana 1 que empieza en diciembre: es de enero de su gestión.
const mesDe = (s: Semana) => (s.lunes < `${s.gestion}-01` ? `${s.gestion}-01` : s.lunes.slice(0, 7));

// La camioneta paga por mes: las semanas que devuelve el servidor, juntas por mes (mesDe). El precio sigue
// siendo por semana y los límites son los de siempre: libres son las sin pagar que hoy se pueden cobrar, las que marca la casilla del mes.
// pasada: el mes es de una gestión anterior (el servidor solo da lo que se debe de ella).
// total: las semanas que tiene el mes; semanas: las que dio el servidor (pueden ser menos: las de antes del alta no se deben).
// despues: las que vienen tras la última dada; las que faltan antes (alta, baja) no se deben.
export type Mes = { clave: string; nombre: string; total: number; semanas: number; pagadas: number; libres: Semana[]; pasada: boolean; despues: number };

const DIA = 86_400_000;
function lunesDelMes(s: Semana): string[] {
  const primera = Date.parse(s.lunes) - 7 * DIA * (s.semana - 1);
  const lunes = Array.from({ length: 52 }, (_, k) => new Date(primera + 7 * DIA * k).toISOString().slice(0, 10));
  return lunes.filter((l) => mesDe({ ...s, lunes: l }) === mesDe(s));
}
export function porMeses(semanas: Semana[], puedeCobrar: boolean, limite: number | null = null): Mes[] {
  const meses: Mes[] = [];
  const enCurso = semanas.find((s) => s.actual)?.gestion ?? gestionBase(semanas);
  for (const s of semanas) {
    const clave = mesDe(s);
    let m = meses.find((x) => x.clave === clave);
    if (!m) meses.push((m = { clave, nombre: new Intl.DateTimeFormat("es-BO", { month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${clave}-01`)), total: lunesDelMes(s).length, despues: 0, semanas: 0, pagadas: 0, libres: [], pasada: s.gestion < enCurso }));
    m.semanas++;
    m.despues = lunesDelMes(s).filter((l) => l > s.lunes).length;
    if (estaPagada(s)) m.pagadas++;
    else if (seleccionable(s, puedeCobrar, limite)) m.libres.push(s);
  }
  return meses;
}

// La tecla M: el primer mes con algo libre sin marcar, incluidas sus atrasadas.
export const siguienteMes = (meses: Mes[], marcadas: Set<string>) => meses.find((m) => m.libres.some((s) => !marcadas.has(s.lunes)));

// La casilla del mes: con todas sus semanas libres marcadas, las quita; si no, las marca todas. Las exigidas vuelven solas (conExigidas).
export function alternarMes(sel: Set<string>, mes: Mes, marcadas: Set<string>, semanas: Semana[] = [], limite: number | null = null): Set<string> {
  const n = new Set(sel);
  const quitar = mes.libres.every((s) => marcadas.has(s.lunes));
  for (const s of mes.libres) {
    if (quitar) n.delete(s.lunes);
    else n.add(s.lunes);
  }
  return enOrden(sel, n, semanas, limite);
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
