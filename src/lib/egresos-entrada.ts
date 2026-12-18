import { aBs, parsearMonto } from "./dinero.ts";
import { UUID } from "./socios-entrada.ts";

// Entrada del formulario de egresos. La misma función corre en el navegador (aviso temprano) y en el Server Action (frontera de confianza);
// la base de datos sigue siendo quien decide las reglas de negocio (saldo, concepto, caja).
export type RetencionEntrada = { cuenta: string; base: string; importe: string; respaldo: string };
export type EntradaEgreso = {
  caja: string;
  concepto: string;
  importe: string;
  fondo: string;
  persona: string; // id de la persona registrada, o ""
  beneficiario: string; // nombre libre; se ignora si hay persona
  glosa: string;
  respaldo: string;
  retenciones: RetencionEntrada[];
};
export const VACIA: EntradaEgreso = { caja: "", concepto: "", importe: "", fondo: "", persona: "", beneficiario: "", glosa: "", respaldo: "", retenciones: [] };

// Control y dirección de texto (bidi): se imprimen en un comprobante firmado. Igual que los checks de la tabla.
const MALOS = /[\u0001-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]/;
const MALOS_GLOSA = /[\u0001-\u0009\u000b-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]/;
export const MAX_IMPORTE = 99999999; // centavos: 999.999,99, lo que el monto en letras del comprobante puede expresar

const s = (v: unknown) => (typeof v === "string" ? v : "");
const colapsar = (t: string) => t.replace(/\s+/g, " ").trim();

export type Validada = { ok: true; datos: Record<string, unknown>; bruto: number; neto: number } | { ok: false; error: string; campo: string };
const mal = (campo: string, error: string): Validada => ({ ok: false, campo, error });

export function validarEgreso(e: EntradaEgreso): Validada {
  const caja = s(e.caja).trim();
  const concepto = s(e.concepto).trim();
  if (!caja || caja.length > 20) return mal("caja", "Elige la caja.");
  if (!concepto || concepto.length > 40) return mal("concepto", "Elige el concepto.");
  const bruto = parsearMonto(s(e.importe));
  if (bruto === null || bruto <= 0) return mal("importe", "El importe debe ser un monto como 120 o 120,50.");
  if (bruto > MAX_IMPORTE) return mal("importe", "El importe no puede pasar de 999.999,99: el comprobante no podría escribirlo en letras.");
  const persona = s(e.persona).trim();
  if (persona && !UUID.test(persona)) return mal("beneficiario", "Elige de nuevo a la persona beneficiaria.");
  const ben = colapsar(s(e.beneficiario));
  if (!persona) {
    if (!ben) return mal("beneficiario", "Indica quién recibe el pago: una persona registrada o un nombre.");
    if (ben.length > 200) return mal("beneficiario", "El beneficiario admite hasta 200 caracteres.");
    if (MALOS.test(ben)) return mal("beneficiario", "El beneficiario contiene caracteres no permitidos.");
  }
  const glosa = s(e.glosa).trim();
  if (!glosa) return mal("glosa", "La glosa es obligatoria: explica el motivo del pago.");
  if (glosa.length > 500) return mal("glosa", "La glosa admite hasta 500 caracteres.");
  if (MALOS_GLOSA.test(glosa)) return mal("glosa", "La glosa contiene caracteres no permitidos.");
  const respaldo = s(e.respaldo).trim();
  if (!respaldo) return mal("respaldo", "El respaldo es obligatorio: número de factura o recibo, o escribe «sin respaldo».");
  if (respaldo.length > 200) return mal("respaldo", "El respaldo admite hasta 200 caracteres.");
  if (MALOS.test(respaldo)) return mal("respaldo", "El respaldo contiene caracteres no permitidos.");
  const fondo = s(e.fondo).trim();
  if (fondo.length > 20) return mal("fondo", "Elige el fondo de la lista.");

  // Una fila sin ningún dato no cuenta: la sección de retenciones va vacía por defecto.
  const filas = (Array.isArray(e.retenciones) ? e.retenciones : []).filter((r) => [r?.cuenta, r?.base, r?.importe, r?.respaldo].some((x) => s(x).trim() !== ""));
  if (filas.length > 10) return mal("retenciones", "Máximo 10 retenciones.");
  const rets: Record<string, unknown>[] = [];
  let suma = 0;
  for (const [i, r] of filas.entries()) {
    const n = i + 1;
    const cuenta = s(r.cuenta).trim();
    const imp = parsearMonto(s(r.importe));
    const base = s(r.base).trim() === "" ? undefined : parsearMonto(s(r.base));
    const resp = s(r.respaldo).trim();
    if (!cuenta || cuenta.length > 20) return mal("retenciones", `Retención ${n}: indica el código de la cuenta.`);
    if (imp === null || imp <= 0) return mal("retenciones", `Retención ${n}: el importe debe ser un monto como 13 o 13,50.`);
    if (base === null) return mal("retenciones", `Retención ${n}: la base debe ser un monto como 100 o 100,50, o déjala vacía.`);
    if (!resp) return mal("retenciones", `Retención ${n}: el respaldo es obligatorio.`);
    if (resp.length > 200 || MALOS.test(resp)) return mal("retenciones", `Retención ${n}: el respaldo es muy largo o tiene caracteres no permitidos.`);
    suma += imp;
    rets.push({ cuenta, importe: aBs(imp), respaldo: resp, ...(base === undefined ? {} : { base: aBs(base) }) });
  }
  if (suma >= bruto) return mal("retenciones", "Las retenciones deben ser menores que el importe: la caja entrega el resto.");

  const datos: Record<string, unknown> = { caja, concepto, importe: aBs(bruto), glosa, respaldo, ...(persona ? { persona_id: persona } : { beneficiario: ben }) };
  if (fondo) datos.fondo = fondo;
  if (rets.length) datos.retenciones = rets;
  return { ok: true, datos, bruto, neto: bruto - suma };
}
