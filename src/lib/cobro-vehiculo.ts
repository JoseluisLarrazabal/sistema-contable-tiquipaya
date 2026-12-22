import { aCentavos } from "./dinero.ts";
import { listaSemanas, seleccionable, type Semana, type SemanaRef } from "./semanas.ts";

// Lo que la ventanilla sabe de un vehículo (cobro_vehiculo). Los importes llegan en Bs y aquí quedan en centavos. Nada se calcula aquí:
// qué se cobra, cuánto falta y por qué no se puede cobrar lo decide el servidor.
export type Cobra = "hoja" | "frecuencia_semanal" | "frecuencia_volqueta";
export type Unidad = "hojas" | "semanas";
export type Pendiente = { gestion: number; faltante: number; total: number | null };
export type Nivelacion = {
  // La gestión que toca nivelar ahora (la más antigua que se debe) y su detalle.
  gestion: number; estado: "al_dia" | "falta" | "sin_datos"; exento: boolean; base: number; nivelado: number; minimo: number; faltante: number;
  precio: number | null; total: number | null; bloquea: boolean; motivo: string | null;
  pendientes: Pendiente[]; total_pendiente: number | null; sin_datos_de: number | null; bloquea_desde: number | null;
};
export type DatosCobro = {
  cobra: Cobra | null; concepto: { codigo: string; nombre: string } | null; precio: number | null; motivo: string | null;
  semanas: Semana[]; nivelacion: Nivelacion | null;
  atrasadas: { precio: number | null; motivo: string | null } | null; // solo hoja de ruta: la tarifa de las semanas ya transcurridas
};

type Bs = number | string | null;
const cent = (x: Bs) => (x === null || x === undefined ? null : aCentavos(Number(x)));
type NivelacionBs = Omit<Nivelacion, "precio" | "total" | "total_pendiente" | "pendientes"> & { precio: Bs; total: Bs; total_pendiente: Bs; pendientes: { gestion: number; faltante: number; total: Bs }[] };

export function leerDatosCobro(j: Record<string, unknown>): DatosCobro {
  const n = j.nivelacion as NivelacionBs | undefined | null;
  const a = j.atrasadas as { precio: Bs; motivo: string | null } | undefined | null;
  return {
    cobra: (j.cobra as Cobra | null) ?? null,
    concepto: (j.concepto as DatosCobro["concepto"]) ?? null,
    precio: cent(j.precio as Bs),
    motivo: (j.motivo as string | null) ?? null,
    semanas: (j.semanas as Semana[]) ?? [],
    atrasadas: a ? { precio: cent(a.precio), motivo: a.motivo } : null,
    nivelacion: n ? { ...n, precio: cent(n.precio), total: cent(n.total), total_pendiente: cent(n.total_pendiente), pendientes: (n.pendientes ?? []).map((p) => ({ ...p, total: cent(p.total) })) } : null,
  };
}

// Por qué no se puede cobrar, en una frase. Lo de configuración lo arregla Contabilidad, no la ventanilla.
export function motivoSinCobro(d: DatosCobro): string | null {
  if (d.motivo === null) return null;
  return `No se le puede cobrar: ${d.motivo}.${/^(falta|el concepto)/.test(d.motivo) ? " Avisa a Contabilidad." : ""}`;
}

// desde: la primera gestión cuyas semanas no se pueden vender; null si no bloquea nada.
export type AvisoNivelacion =
  | { tipo: "falta"; unidad: Unidad; desde: number | null; bloquea: boolean; gestion: number; faltante: number; precio: number | null; total: number | null; noPuede: string | null; pendientes: Pendiente[]; totalPendiente: number | null; sinDatosDe: number | null }
  | { tipo: "sin_datos"; unidad: Unidad; desde: number | null; bloquea: boolean; gestion: number };

// noPuede: lo que impide cobrar la nivelación aunque falte (concepto o tarifa sin configurar, rol sin permiso): se muestra y no se ofrece el botón.
export function avisoNivelacion(d: DatosCobro): AvisoNivelacion | null {
  const n = d.nivelacion;
  if (d.cobra === null || d.motivo !== null || !n) return null;
  const comun = { unidad: (d.cobra === "hoja" ? "hojas" : "semanas") as Unidad, desde: n.bloquea_desde, bloquea: n.bloquea, gestion: n.gestion };
  if (n.estado === "sin_datos") return { tipo: "sin_datos", ...comun };
  if (n.estado === "falta") return { tipo: "falta", ...comun, faltante: n.faltante, precio: n.precio, total: n.total, noPuede: n.motivo, pendientes: n.pendientes, totalPendiente: n.total_pendiente, sinDatosDe: n.sin_datos_de };
  return null;
}

export type Modo = "hoja" | "frecuencia_semanal" | "nivelacion";
export type Vista = {
  modo: Modo | null; aviso: AvisoNivelacion | null;
  semanasActivas: boolean; // hay semanas que se pueden elegir
  limite: number | null; // última gestión vendible; las posteriores están bloqueadas (null: ninguna lo está)
  hayVendibles: boolean;
};
// modo: lo que el panel cobra ahora; null si no se puede cobrar nada. Una nivelación o unos datos por cargar bloquean las semanas desde la
// gestión que dice el servidor: las anteriores se venden normalmente. El panel pasa a nivelación solo si pidieron cobrarla o si no queda
// ninguna semana vendible.
export function vistaCobro(d: DatosCobro | null, nivelando: boolean): Vista {
  if (!d || d.cobra === null || d.motivo !== null) return { modo: null, aviso: null, semanasActivas: false, limite: null, hayVendibles: false };
  const aviso = avisoNivelacion(d);
  const limite = aviso?.desde != null ? aviso.desde - 1 : null;
  const hayVendibles = d.semanas.some((s) => seleccionable(s, true, limite));
  const pagaNivel = aviso?.tipo === "falta" && aviso.noPuede === null && (nivelando || (aviso.bloquea && !hayVendibles));
  const propio: Modo = d.cobra === "hoja" ? "hoja" : "frecuencia_semanal"; // la volqueta cobra sus semanas como la frecuencia semanal
  const modo: Modo = pagaNivel ? "nivelacion" : propio;
  return { modo, aviso, semanasActivas: modo === propio && hayVendibles, limite, hayVendibles };
}

// Por qué una semana está bloqueada, para su nombre accesible.
export function motivoBloqueo(aviso: AvisoNivelacion | null): string {
  if (!aviso?.bloquea) return "";
  if (aviso.tipo === "sin_datos") return `bloqueada: faltan los datos de ${aviso.gestion}`;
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

type ReciboCobro = { uso: string; gestion: number | null; semana: number | null; cantidad: number; semanas?: SemanaRef[] | null; unidad?: Unidad };
// Qué pagó cada recibo, en una línea: las semanas o la gestión que el socio reclama.
export function detalleDeRecibo(r: ReciboCobro): string {
  const de = (s: string) => `${s} semana ${r.semana} de ${r.gestion}`;
  switch (r.uso) {
    case "hoja": return de("Hoja");
    case "atrasadas": return `Sin hoja de ruta: ${r.cantidad === 1 ? "semana" : "semanas"} ${listaSemanas(r.semanas ?? [{ gestion: r.gestion!, semana: r.semana! }])}`;
    case "frecuencia_semanal": return r.semanas && r.semanas.length > 1 ? `Frecuencia semanas ${listaSemanas(r.semanas)}` : de("Frecuencia");
    case "frecuencia_anual": return `Frecuencia anual ${r.gestion}`; // recibos anteriores a la frecuencia semanal de volquetas
    case "nivelacion": return `Nivelación ${r.gestion}: ${cuantas(r.cantidad, r.unidad ?? "hojas")}`;
    default: return "Ahorro";
  }
}
