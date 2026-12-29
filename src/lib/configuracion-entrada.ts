import { fecha, Invalida, texto, uuid } from "./socios-entrada.ts";
import { fechaReal, hoyIso } from "./fechas.ts";

// Entrada de los formularios de /configuracion, validada en el servidor. La BD sigue siendo quien decide las reglas de negocio.
export { fecha, Invalida, texto, uuid };

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

// Series que el sindicato configura: las cuatro de la lista guiada y las dos que el backlog prevé (NUM-01).
export const SERIES: Record<string, string> = {
  HR: "Hojas de ruta", DT: "Derecho al trabajo", AH: "Ahorro", MV: "Materiales y otros cobros", EG: "Egresos", IN: "Ingresos", TR: "Traspasos",
  RC: "Cobros de deudas y préstamos",
};
export const CAJA_TIPOS: Record<string, string> = { ingresos: "General", ahorro: "Ahorro" };
export const MONEDAS = ["BOB", "USD"] as const;
const MAX_NUMERO = 99_999_999;

const CODIGO = /^[A-Za-z0-9_-]{1,20}$/;

export function codigo(f: FormData, k: string, etiqueta = "Código"): string {
  const v = texto(f, k, etiqueta, 20, true)!;
  if (!CODIGO.test(v)) throw new Invalida(`${etiqueta}: solo letras, números, guion y guion bajo, sin espacios.`);
  return v;
}

// El año que el formulario mostró al confirmar; la base lo rechaza si ya cambió.
export function anioConfirmado(f: FormData, k: string): number {
  const v = crudo(f, k);
  if (!/^\d{4}$/.test(v)) throw new Invalida("Recarga la página y vuelve a confirmar la serie.");
  return Number(v);
}

// Una gestión no se puede deshacer y abrir_gestion exige continuidad: un año mal escrito (2062) bloquearía la contabilidad.
// La primera: el año en curso o el anterior. Las siguientes: hasta el año en curso + 1. `ultimo` = año de la última gestión abierta.
// La casilla confirma el año escrito (su valor es ese año), no solo «sí».
export function anioGestion(f: FormData, k: string, ultimo: number | null, hoy = hoyIso()): number {
  const v = crudo(f, k);
  if (!/^\d{4}$/.test(v)) throw new Invalida("Año: escribe cuatro cifras, por ejemplo 2026.");
  const anio = Number(v), actual = Number(hoy.slice(0, 4));
  if (ultimo === null && anio !== actual && anio !== actual - 1) throw new Invalida(`La primera gestión solo puede ser ${actual - 1} o ${actual}.`);
  if (ultimo !== null && anio > actual + 1) throw new Invalida(`Solo se puede abrir hasta la gestión ${actual + 1}.`);
  if (f.get("confirmo") !== v) throw new Invalida(`Marca la casilla para confirmar que abres la gestión ${v}.`);
  return anio;
}

export function codigoSerie(f: FormData, k: string): string {
  const v = crudo(f, k);
  if (!Object.hasOwn(SERIES, v)) throw new Invalida("Elige la serie.");
  return v;
}

// El último número ya emitido se escribe dos veces y se confirma con la casilla: un error aquí corre la numeración de todo el año.
export function numeroInicial(f: FormData, k: string): number {
  const a = crudo(f, k), b = crudo(f, `${k}2`);
  if (!/^\d{1,8}$/.test(a)) throw new Invalida(`Número: solo cifras, de 0 a ${MAX_NUMERO}.`);
  if (a !== b) throw new Invalida("Los dos números no coinciden: revísalos.");
  if (Number(a) > MAX_NUMERO) throw new Invalida("El número es demasiado grande.");
  if (f.get("confirmo") !== "si") throw new Invalida("Marca la casilla para confirmar el número inicial.");
  return Number(a);
}

export function tipoCaja(f: FormData, k: string): string {
  const v = crudo(f, k);
  if (!Object.hasOwn(CAJA_TIPOS, v)) throw new Invalida("Elige el tipo de caja.");
  return v;
}

export function moneda(f: FormData, k: string): (typeof MONEDAS)[number] {
  const v = crudo(f, k);
  if (!(MONEDAS as readonly string[]).includes(v)) throw new Invalida("Elige la moneda.");
  return v as (typeof MONEDAS)[number];
}

// Código de cuenta del plan (1, 2, 3, 5 o 7 cifras): la BD comprueba además que sirva en el plan vigente.
export function cuenta(f: FormData, k: string): string {
  const v = texto(f, k, "Cuenta contable", 7, true)!;
  if (!/^\d+$/.test(v) || ![1, 2, 3, 5, 7].includes(v.length)) throw new Invalida("Cuenta contable: solo cifras, de 1, 2, 3, 5 o 7 dígitos.");
  return v;
}

// Inicio de vigencia de un fondo nuevo: vacío es hoy; nunca futura.
export function desdeFondo(f: FormData, k: string, hoy = hoyIso()): string {
  return fecha(f, k, hoy) ?? hoy;
}

// Vigencia de un plan: día 1 de un mes, entre 5 años atrás y el año próximo (un 2062 por error dejaría el plan «futuro» y bloquearía los siguientes).
// La casilla confirma exactamente «plan|fecha»: si cambia el plan o la fecha, la confirmación anterior ya no vale.
export function vigenciaPlan(f: FormData, kPlan: string, kFecha: string, hoy = hoyIso()): { plan: string; desde: string } {
  const plan = uuid(f, kPlan);
  const desde = crudo(f, kFecha);
  const y = Number(hoy.slice(0, 4));
  if (!fechaReal(desde) || !desde.endsWith("-01")) throw new Invalida("La fecha de vigencia debe ser el primer día de un mes.");
  if (Number(desde.slice(0, 4)) < y - 5 || Number(desde.slice(0, 4)) > y + 1) throw new Invalida(`La vigencia debe estar entre ${y - 5} y ${y + 1}.`);
  if (f.get("confirmo") !== `${plan}|${desde}`) throw new Invalida("Marca la casilla para confirmar la activación de este plan en esa fecha.");
  return { plan, desde };
}
