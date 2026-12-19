import { aBs, parsearMonto } from "./dinero.ts";
import { UUID } from "./socios-entrada.ts";

// Entrada del formulario de egresos. La misma función corre en el navegador (aviso temprano) y en el Server Action (frontera de confianza);
// la base de datos sigue siendo quien decide las reglas de negocio (saldo, concepto, caja).
export type EntradaEgreso = {
  caja: string;
  concepto: string;
  importe: string;
  fondo: string;
  persona: string; // id de la persona registrada, o ""
  beneficiario: string; // nombre libre; se ignora si hay persona
  glosa: string;
  respaldo: string;
};
export const VACIA: EntradaEgreso = { caja: "", concepto: "", importe: "", fondo: "", persona: "", beneficiario: "", glosa: "", respaldo: "" };

// Control, dirección de texto (bidi) e invisibles (ancho cero, guion blando U+00AD, rellenos hangul U+115F/U+1160/U+3164/U+FFA0, U+061C, U+2060, U+FEFF): se imprimen en un comprobante firmado y esquivarían el aviso
// de duplicado. Igual que los checks de la tabla; aquí también se rechaza NUL, que la base ni siquiera recibe.
export const MALOS = /[\u0000-\u001f\u007f-\u009f\u061c\u200b-\u200f\u202a-\u202e\u2060\u2066-\u2069\ufeff\u00ad\u115f\u1160\u3164\uffa0]/;
export const MALOS_GLOSA = /[\u0000-\u0009\u000b-\u001f\u007f-\u009f\u061c\u200b-\u200f\u202a-\u202e\u2060\u2066-\u2069\ufeff\u00ad\u115f\u1160\u3164\uffa0]/;
// Centavos: el monto en letras del comprobante expresa de 0,10 a 999.999,99.
export const MIN_IMPORTE = 10;
export const MAX_IMPORTE = 99999999;

export const s = (v: unknown) => (typeof v === "string" ? v : "");
// MALOS se prueba sobre el texto crudo: trim() y \s de JS también se comen U+FEFF, y no deben dejarlo pasar en silencio. En el beneficiario solo se
// colapsan los espacios ASCII que la base también colapsa.
export const colapsar = (t: string) => t.normalize("NFC").replace(/\s+/g, " ").trim();
// Un sustituto suelto (mitad de un emoji cortado) no se puede guardar ni imprimir; la base lo rechazaría con un error genérico.
export const bienFormado = (t: string) => (t as string & { isWellFormed?: () => boolean }).isWellFormed?.() !== false;

export type Validada = { ok: true; datos: Record<string, unknown>; importe: number } | { ok: false; error: string; campo: string };
const mal = (campo: string, error: string): Validada => ({ ok: false, campo, error });

export function validarEgreso(e: EntradaEgreso): Validada {
  const caja = s(e.caja).trim();
  const concepto = s(e.concepto).trim();
  if (!caja || caja.length > 20) return mal("caja", "Elige la caja.");
  if (!concepto || concepto.length > 40) return mal("concepto", "Elige el concepto.");
  const importe = parsearMonto(s(e.importe));
  if (importe === null || importe <= 0) return mal("importe", "El importe debe ser un monto como 120 o 120,50.");
  if (importe < MIN_IMPORTE) return mal("importe", "El importe mínimo es 0,10: el comprobante no podría escribirlo en letras.");
  if (importe > MAX_IMPORTE) return mal("importe", "El importe no puede pasar de 999.999,99: el comprobante no podría escribirlo en letras.");
  const persona = s(e.persona).trim();
  if (persona && !UUID.test(persona)) return mal("beneficiario", "Elige de nuevo a la persona beneficiaria.");
  const ben = colapsar(s(e.beneficiario));
  if (!persona) {
    if (!ben) return mal("beneficiario", "Indica quién recibe el pago: una persona registrada o un nombre.");
    if (ben.length > 200) return mal("beneficiario", "El beneficiario admite hasta 200 caracteres.");
    if (MALOS.test(s(e.beneficiario).replace(/[ \t\n\v\f\r]+/g, " ")) || !bienFormado(s(e.beneficiario))) return mal("beneficiario", "El beneficiario contiene caracteres no permitidos.");
  }
  const glosa = s(e.glosa).trim();
  if (!glosa) return mal("glosa", "La glosa es obligatoria: explica el motivo del pago.");
  if (glosa.length > 500) return mal("glosa", "La glosa admite hasta 500 caracteres.");
  if (MALOS_GLOSA.test(s(e.glosa)) || !bienFormado(s(e.glosa))) return mal("glosa", "La glosa contiene caracteres no permitidos.");
  const respaldo = s(e.respaldo).trim();
  if (!respaldo) return mal("respaldo", "El respaldo es obligatorio: número de factura o recibo, o escribe «sin respaldo».");
  if (respaldo.length > 200) return mal("respaldo", "El respaldo admite hasta 200 caracteres.");
  if (MALOS.test(s(e.respaldo)) || !bienFormado(s(e.respaldo))) return mal("respaldo", "El respaldo contiene caracteres no permitidos.");
  const fondo = s(e.fondo).trim();
  if (fondo.length > 20) return mal("fondo", "Elige el fondo de la lista.");

  // «fondo» va siempre (null = sin fondo): el servidor distingue «no elegí fondo» de «esta pantalla no conoce el fondo del concepto».
  const datos: Record<string, unknown> = { caja, concepto, importe: aBs(importe), fondo: fondo || null, glosa, respaldo, ...(persona ? { persona_id: persona } : { beneficiario: ben }) };
  return { ok: true, datos, importe };
}
