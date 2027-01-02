import type { Habitual } from "./ahorro-habitual.ts";
import type { Suyo } from "./buscar.ts";
import { aCentavos } from "./dinero.ts";
import { hoyIso } from "./fechas.ts";
import { listaSemanas, seleccionable, type Semana, type SemanaRef } from "./semanas.ts";

// Lo que la ventanilla sabe de un vehículo (cobro_vehiculo). Los importes llegan en Bs y aquí quedan en centavos. Nada se calcula aquí:
// qué se cobra, cuánto falta y por qué no se puede cobrar lo decide el servidor.
// Cada modalidad cobra lo suyo: hoja de ruta, frecuencia semanal (radiomóvil), de camionetas, o el pago anual (volqueta).
// derecho_trabajo: el vehículo de línea marcado paga por semana en lugar de la hoja.
export type Cobra = "hoja" | "derecho_trabajo" | "frecuencia_semanal" | "frecuencia_camioneta" | "frecuencia_anual";
export type Unidad = "hojas" | "semanas";
// Cada gestión se cobra al precio que regía en ella.
// antes52: la gestión en curso no se nivela hasta vender su semana 52.
// motivo: la gestión tiene una deuda con pagos parciales (total = lo que queda) o con otro importe.
export type Pendiente = { gestion: number; faltante: number; precio: number | null; total: number | null; antes52?: boolean; motivo?: string };
export type Nivelacion = {
  // La gestión que toca nivelar ahora (la más antigua que se debe) y su detalle.
  gestion: number; estado: "al_dia" | "falta" | "sin_datos" | "revisar"; exento: boolean; base: number; nivelado: number; minimo: number; faltante: number;
  precio: number | null; total: number | null; bloquea: boolean; motivo: string | null; antes52?: boolean;
  pendientes: Pendiente[]; total_pendiente: number | null; sin_datos_de: number | null; bloquea_desde: number | null;
};
// Lo que quedó de la gestión anterior. sin_datos y revisar: no se sabe; lo resuelve Contabilidad en la ficha del vehículo.
// exento: no hay deuda cargada, que no es lo mismo que haberla pagado. derecho: semanas de derecho al trabajo sin pagar, que no son hojas.
export type GestionAnterior = { gestion: number; estado: "al_dia" | "exento" | "falta" | "revisar" | "sin_datos"; faltante: number; derecho?: number };
export function textoAnterior(a: GestionAnterior, cobra: Cobra | null): string {
  const derecho = a.derecho ? `${cuantas(a.derecho, "semanas")} de derecho al trabajo` : "";
  const hojas = () => (cobra === "frecuencia_anual" ? "la anualidad" : cuantas(a.faltante, cobra === "hoja" || cobra === "derecho_trabajo" ? "hojas" : "semanas"));
  const otro = a.estado === "revisar" ? "por revisar en Contabilidad" : "sin datos cargados";
  const dice = a.estado === "falta" ? `debe ${[a.faltante || !derecho ? hojas() : "", derecho].filter(Boolean).join(" y ")}`
    : a.estado === "al_dia" ? "no debe" : a.estado === "exento" ? "sin deuda cargada" : derecho ? `${otro}; debe ${derecho}` : otro;
  return `Gestión ${a.gestion}: ${dice}`;
}
export type DatosCobro = {
  anterior?: GestionAnterior | null;
  cobra: Cobra | null; concepto: { codigo: string; nombre: string } | null; precio: number | null; motivo: string | null;
  semanas: Semana[]; nivelacion: Nivelacion | null;
  atrasadas: { precio: number | null; motivo: string | null } | null; // solo hoja de ruta: la tarifa de las semanas ya transcurridas
  anual: Anual | null; // solo volqueta
  autorizacion: Autorizacion | null;
  bloqueo: string | null; // motivo del bloqueo del socio: solo se cobra lo atrasado
  ahorroCerrado: boolean; // fuera de plazo el ahorro no va con la hoja
  canaston: CanastonPorVencer | null;
  cuenta: CuentaHoja | null; // solo hoja de ruta
  // Del titular, solo con hoja de ruta y fuera del talonario; importe por semana.
  habitual: Habitual | null;
  baja: boolean; titular: string | null; // a la fecha del cobro: con el talonario, la del recibo
  suyos: Suyo[]; // los vehículos en servicio de su titular, hoy
  // Solo en vehículos con derecho al trabajo. primero: las hojas anteriores que hay que pagar antes.
  derecho: { desde: string | null; primero: string | null } | null;
};
// Vehículo de hoja de ruta (pague hoja o derecho), gestión en curso. debe: hojas; derecho: semanas de derecho; anteriores: de ambos.
// pagadas: hojas compradas y niveladas. Además: lo que debe y lo que le falta para el mínimo. desde_semana: entró a mitad de año.
// minimo y faltan no vienen si está exento o la gestión está por revisar. reducido: debe más del margen; a cuánto baja y cuántas pagar.
export type CuentaHoja = { gestion: number; debe: number; derecho?: number; anteriores?: number; pagadas?: number; desde_semana?: number; minimo?: number; faltan?: number; reducido?: { minimo: number; margen: number; paga: number } };

// Los datos de encima de la rejilla. En hoja de ruta los cuenta la base (la rejilla también ofrece semanas anteriores a su alta y no
// muestra a la vez hojas y derecho); en frecuencia son lo atrasado más la semana en curso sin pagar. anteriores: de gestiones pasadas.
export function cuentaDeSemanas(d: DatosCobro, gestion: number) {
  const suyas = d.semanas.filter((s) => s.gestion === gestion && s.recibo).length;
  const c = d.cuenta;
  // La rejilla de derecho al trabajo trae sus semanas, no las hojas: se suman.
  if (c) return { pagadas: (c.pagadas ?? 0) + (d.cobra === "hoja" && c.pagadas !== undefined ? 0 : suyas), debe: c.debe + (c.derecho ?? 0), anteriores: c.anteriores ?? 0 };
  const debidas = d.semanas.filter((s) => !s.recibo && !s.condonada && (s.debe || (s.orden && s.actual)));
  return { pagadas: suyas, debe: debidas.filter((s) => s.gestion === gestion).length, anteriores: debidas.filter((s) => s.gestion < gestion).length };
}
// Contabilidad lo deja seguir comprando aunque deba gestiones anteriores. gestion: la que se está cobrando ahora.
// Le faltan hojas o semanas para el Canastón de esa gestión y el plazo vence en 30 días o menos.
export type CanastonPorVencer = { gestion: number; limite: string; dias: number; pagadas: number; faltan: number; minimo: number };
export type Autorizacion = { motivo: string; desde: string; gestion: number };
// motivo: por qué no se cobra en la ventanilla (deuda con pagos parciales o con otro importe).
export type AnualDebida = { gestion: number; estado: "falta" | "sin_datos" | "revisar"; precio: number | null; motivo?: string };
export type Anual = { debidas: AnualDebida[]; pagadas: { gestion: number; recibo: string; pagada_el: string }[] };

type Bs = number | string | null;
const cent = (x: Bs) => (x === null || x === undefined ? null : aCentavos(Number(x)));
type NivelacionBs = Omit<Nivelacion, "precio" | "total" | "total_pendiente" | "pendientes"> & { precio: Bs; total: Bs; total_pendiente: Bs; pendientes: { gestion: number; faltante: number; precio: Bs; total: Bs; motivo?: string }[] };

type HabitualBase = Omit<Habitual, "importe" | "ahorradas"> & { importe: Bs; con_ahorro?: SemanaRef[] };
// La base dice las semanas que ya tienen ahorro; la pantalla marca por lunes.
function habitualDe({ con_ahorro, ...h }: HabitualBase, semanas: Semana[]): Habitual {
  const ahorradas = semanas.filter((s) => con_ahorro?.some((c) => c.gestion === s.gestion && c.semana === s.semana)).map((s) => s.lunes);
  return { ...h, importe: cent(h.importe), desde: h.desde ?? null, ...(ahorradas.length ? { ahorradas } : {}) };
}

export function leerDatosCobro(j: Record<string, unknown>): DatosCobro {
  const n = j.nivelacion as NivelacionBs | undefined | null;
  const a = j.atrasadas as { precio: Bs; motivo: string | null } | undefined | null;
  const an = j.anual as { debidas: (Omit<AnualDebida, "precio"> & { precio: Bs })[]; pagadas: Anual["pagadas"] } | undefined | null;
  const h = j.habitual as HabitualBase | undefined;
  const v = j.vehiculo as { baja?: boolean; titular?: string | null } | undefined;
  return {
    anterior: (j.anterior as GestionAnterior | undefined | null) ?? null,
    baja: v?.baja ?? false,
    titular: v?.titular ?? null,
    suyos: (j.suyos as Suyo[] | undefined) ?? [],
    derecho: (j.derecho as DatosCobro["derecho"] | undefined) ?? null,
    cobra: (j.cobra as Cobra | null) ?? null,
    concepto: (j.concepto as DatosCobro["concepto"]) ?? null,
    precio: cent(j.precio as Bs),
    motivo: (j.motivo as string | null) ?? null,
    semanas: ((j.semanas as (Omit<Semana, "precio"> & { precio?: Bs })[]) ?? []).map(({ precio, ...s }) => (precio === undefined ? s : { ...s, precio: cent(precio) })),
    atrasadas: a ? { precio: cent(a.precio), motivo: a.motivo } : null,
    anual: an ? { debidas: an.debidas.map((d) => ({ ...d, precio: cent(d.precio) })), pagadas: an.pagadas } : null,
    autorizacion: (j.autorizacion as Autorizacion | undefined) ?? null,
    bloqueo: (j.bloqueo as string | undefined) ?? null,
    ahorroCerrado: j.ahorro_cerrado === true,
    habitual: h ? habitualDe(h, (j.semanas as Semana[] | undefined) ?? []) : null,
    canaston: (j.canaston as CanastonPorVencer | undefined) ?? null,
    cuenta: (j.cuenta as CuentaHoja | undefined) ?? null,
    nivelacion: n ? { ...n, precio: cent(n.precio), total: cent(n.total), total_pendiente: cent(n.total_pendiente), pendientes: (n.pendientes ?? []).map((p) => ({ ...p, precio: cent(p.precio), total: cent(p.total) })) } : null,
  };
}

// Por qué no se puede cobrar, en una frase. Lo de configuración lo arregla Contabilidad, no la ventanilla.
export function motivoSinCobro(d: DatosCobro): string | null {
  if (d.motivo === null) return null;
  return `No se le puede cobrar: ${d.motivo}.${/^(falta|el concepto)/.test(d.motivo) ? " Avisa a Contabilidad." : ""}`;
}

// Lo que un vehículo tiene sin pagar, para avisar antes de darlo de baja («debe…; tiene…»). null: nada.
export function deudaDe(d: DatosCobro, hoy = hoyIso()): string | null {
  // La gestión en curso: el año del domingo de esta semana. shortcut: supone el calendario por defecto; si se configura otro inicio de gestión, que lo mande la base.
  const domingo = new Date(`${hoy}T00:00:00Z`);
  domingo.setUTCDate(domingo.getUTCDate() + 7 - (domingo.getUTCDay() || 7));
  const anual = d.anual?.debidas.filter((a) => a.gestion <= domingo.getUTCFullYear()) ?? [];
  const libres = d.semanas.filter((s) => !s.recibo && !s.condonada);
  const semanas = libres.filter((s) => s.debe).length;
  // En hoja de ruta lo pasado no viene como «debe».
  const hojas = libres.filter((s) => s.atrasada || s.exigida).length;
  // Lo que la base no puede calcular tampoco se calla.
  const sinCalcular = (e?: string) => e === "sin_datos" || e === "revisar";
  const porRevisar = sinCalcular(d.nivelacion?.estado) || d.nivelacion?.sin_datos_de != null || anual.some((a) => sinCalcular(a.estado));
  const niveles = d.nivelacion?.pendientes.map((p) => p.gestion) ?? [];
  const anuales = anual.filter((a) => a.estado === "falta").map((a) => a.gestion);
  const partes = [semanas && `${semanas} ${semanas === 1 ? "semana" : "semanas"}`, niveles.length && `la nivelación de ${niveles.join(", ")}`, anuales.length && `la frecuencia anual de ${anuales.join(", ")}`].filter(Boolean);
  const frases = [
    partes.length && `debe ${partes.join(" y ")}`,
    hojas && `tiene ${hojas} ${hojas === 1 ? "hoja de una semana pasada" : "hojas de semanas pasadas"} sin comprar`,
    porRevisar && "tiene gestiones por revisar",
    // cobro_vehiculo trae una sola de las dos clases de semana (hoja o derecho), debidas y pagadas.
    d.derecho && "tiene derecho al trabajo: revisa también en Cobrar esas semanas, debidas o ya pagadas",
  ].filter(Boolean);
  return frases.length ? frases.join("; ") : null;
}

// Hasta qué semana futura pagó, para avisarlo antes de darlo de baja. null: no tiene semanas por delante pagadas.
export function adelantoDe(d: DatosCobro, hoy = hoyIso()): string | null {
  const pagadas = d.semanas.filter((s) => s.recibo && s.lunes > hoy);
  if (!pagadas.length) return null;
  const u = pagadas.reduce((a, b) => (b.lunes > a.lunes ? b : a));
  return `ya pagó ${cuantas(pagadas.length, "semanas")} por adelantado, hasta la semana ${u.semana} de ${u.gestion} (la última, con el recibo ${u.recibo}${u.previa ? " del sistema anterior" : ""})`;
}

// desde: la primera gestión cuyas semanas no se pueden vender; null si no bloquea nada.
export type AvisoNivelacion =
  | { tipo: "falta"; unidad: Unidad; desde: number | null; bloquea: boolean; gestion: number; faltante: number; precio: number | null; total: number | null; noPuede: string | null; antes52: boolean; pendientes: Pendiente[]; totalPendiente: number | null; sinDatosDe: number | null }
  | { tipo: "sin_datos"; unidad: Unidad; desde: number | null; bloquea: boolean; gestion: number }
  // Se pagó en parte con otra modalidad y no está completa: nadie la cobra hasta que Contabilidad la revise.
  | { tipo: "revisar"; unidad: Unidad; desde: number | null; bloquea: boolean; gestion: number };

// noPuede: lo que impide cobrar la nivelación aunque falte (concepto o tarifa sin configurar, rol sin permiso): se muestra y no se ofrece el botón.
export function avisoNivelacion(d: DatosCobro): AvisoNivelacion | null {
  const n = d.nivelacion;
  if (d.cobra === null || d.motivo !== null || !n) return null;
  const comun = { unidad: (d.cobra === "hoja" ? "hojas" : "semanas") as Unidad, desde: n.bloquea_desde, bloquea: n.bloquea, gestion: n.gestion };
  if (n.estado === "sin_datos" || n.estado === "revisar") return { tipo: n.estado, ...comun };
  if (n.estado === "falta") return { tipo: "falta", ...comun, faltante: n.faltante, precio: n.precio, total: n.total, noPuede: n.motivo, antes52: !!n.antes52, pendientes: n.pendientes, totalPendiente: n.total_pendiente, sinDatosDe: n.sin_datos_de };
  return null;
}

export type Modo = "hoja" | "frecuencia_semanal" | "frecuencia_anual" | "nivelacion";
export type Vista = {
  modo: Modo | null; aviso: AvisoNivelacion | null;
  semanasActivas: boolean; // hay semanas que se pueden elegir
  limite: number | null; // última gestión vendible; las posteriores están bloqueadas (null: ninguna lo está)
  hayVendibles: boolean;
};
// La gestión anual que se cobra: la más antigua que debe. Con autorización, la que está en curso; atrasada = true vuelve a la más antigua.
export function anualElegida(d: DatosCobro, atrasada: boolean): AnualDebida | null {
  const debidas = d.anual?.debidas ?? [];
  const actual = d.autorizacion && !atrasada ? debidas.find((x) => x.gestion >= d.autorizacion!.gestion) : undefined;
  return actual ?? debidas[0] ?? null;
}

// modo: lo que el panel cobra ahora; null si no se puede cobrar nada. Una nivelación o unos datos por cargar bloquean las semanas desde la
// gestión que dice el servidor: las anteriores se venden normalmente. El panel pasa a nivelación solo si pidieron cobrarla o si no queda
// ninguna semana vendible.
export function vistaCobro(d: DatosCobro | null, nivelando: boolean): Vista {
  const nada: Vista = { modo: null, aviso: null, semanasActivas: false, limite: null, hayVendibles: false };
  if (!d || d.cobra === null || d.motivo !== null) return nada;
  // La volqueta no elige: se paga la gestión más antigua que debe.
  if (d.cobra === "frecuencia_anual") {
    const g = anualElegida(d, nivelando);
    return g?.estado === "falta" && g.precio !== null && !g.motivo ? { ...nada, modo: "frecuencia_anual" } : nada;
  }
  const aviso = avisoNivelacion(d);
  const limite = aviso?.desde != null ? aviso.desde - 1 : null;
  const hayVendibles = d.semanas.some((s) => seleccionable(s, true, limite));
  const pagaNivel = aviso?.tipo === "falta" && aviso.noPuede === null && (nivelando || (aviso.bloquea && !hayVendibles));
  const propio: Modo = d.cobra === "hoja" ? "hoja" : "frecuencia_semanal"; // la camioneta cobra sus semanas como la frecuencia semanal
  const modo: Modo = pagaNivel ? "nivelacion" : propio;
  return { modo, aviso, semanasActivas: modo === propio && hayVendibles, limite, hayVendibles };
}

// Por qué una semana está bloqueada, para su nombre accesible.
export function motivoBloqueo(aviso: AvisoNivelacion | null): string {
  if (!aviso?.bloquea) return "";
  if (aviso.tipo === "sin_datos") return `bloqueada: faltan los datos de ${aviso.gestion}`;
  if (aviso.tipo === "revisar") return `bloqueada: Contabilidad tiene que revisar ${aviso.gestion}`;
  return aviso.pendientes.length > 1 ? "bloqueada hasta nivelar las gestiones pendientes" : `bloqueada hasta cobrar la nivelación de ${aviso.gestion}`;
}

export const cuantas = (n: number, unidad: Unidad) => `${n} ${n === 1 ? unidad.slice(0, -1) : unidad}`;

// «1 a 26», «3» o la lista, para semanas de una misma gestión.
export function rangoDeSemanas(semanas: Semana[]): string {
  const n = semanas.map((s) => s.semana);
  return n.length > 2 && n[n.length - 1] - n[0] === n.length - 1 ? `${n[0]} a ${n[n.length - 1]}` : listaSemanas(semanas, semanas[0]?.gestion);
}

// Por qué hay semanas que no se pueden quitar; null si no hay ninguna. despues: antes hay que cobrar la nivelación.
export function fraseRetorno(semanas: Semana[], unidad: Unidad, despues: boolean): string | null {
  const e = semanas.filter((s) => s.exigida);
  if (!e.length) return null;
  const g = e[0].gestion;
  const causa = unidad === "hojas" ? `No compró ninguna hoja en ${g - 1}` : `No pagó ninguna semana en ${g - 1}`;
  const cuales = `${e.length === 1 ? "la semana" : "las semanas"} ${rangoDeSemanas(e)} de ${g}`;
  return `${causa}: ${despues ? "después de nivelar, " : ""}para volver paga también ${cuales}, ya ${e.length === 1 ? "transcurrida" : "transcurridas"}.`;
}

type ReciboCobro = { uso: string; gestion: number | null; semana: number | null; cantidad: number; semanas?: SemanaRef[] | null; unidad?: Unidad; nivelado?: SemanaRef[] };
// Qué pagó cada recibo, en una línea: las semanas o la gestión que el socio reclama.
export function detalleDeRecibo(r: ReciboCobro): string {
  const de = (s: string) => `${s} semana ${r.semana} de ${r.gestion}`;
  switch (r.uso) {
    case "hoja": return de("Hoja");
    case "atrasadas": return `Sin hoja de ruta: ${r.cantidad === 1 ? "semana" : "semanas"} ${listaSemanas(r.semanas ?? [{ gestion: r.gestion!, semana: r.semana! }])}`;
    // Un recibo de una gestión pasada no lleva la semana en la línea, aunque sea una sola.
    case "frecuencia_semanal":
    case "derecho_trabajo": {
      const que = r.uso === "derecho_trabajo" ? "Derecho al trabajo" : "Frecuencia";
      return r.semanas?.length && (r.semanas.length > 1 || r.semana === null) ? `${que} ${r.semanas.length > 1 ? "semanas" : "semana"} ${listaSemanas(r.semanas)}` : de(que);
    }
    case "frecuencia_anual": return `Frecuencia anual ${r.gestion}`;
    case "nivelacion": return `Nivelación ${r.gestion}: ${cuantas(r.cantidad, r.unidad ?? "hojas")}`;
    default: return r.nivelado ? `Ahorro nivelado: ${r.nivelado.length === 1 ? "semana" : "semanas"} ${listaSemanas(r.nivelado)}` : "Ahorro";
  }
}
