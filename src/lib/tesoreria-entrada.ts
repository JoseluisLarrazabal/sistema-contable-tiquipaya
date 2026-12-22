import { aBs, parsearMonto } from "./dinero.ts";
import { bienFormado, MALOS, MALOS_GLOSA, MAX_IMPORTE, MIN_IMPORTE, s } from "./egresos-entrada.ts";
import { Invalida, UUID } from "./socios-entrada.ts";

// Validación de las pantallas de ahorro, traspasos y tipo de cambio. La misma función corre en el navegador (aviso temprano) y en el Server Action
// (frontera de confianza); la base decide las reglas de negocio (saldo, tasa, caja, rol).
export type Moneda = "BOB" | "USD";
export const MONEDA_TEXTO: Record<Moneda, string> = { BOB: "Bs", USD: "USD" };
export const esMoneda = (m: unknown): m is Moneda => m === "BOB" || m === "USD";
const mal = (campo: string, error: string) => ({ ok: false as const, campo, error });

// ---------------------------------------------------------------- ahorro sin hoja
export type EntradaAhorro = { persona: string; vehiculo: string; importe: string; moneda: string; motivo: string };
export const AHORRO_VACIO: EntradaAhorro = { persona: "", vehiculo: "", importe: "", moneda: "BOB", motivo: "" };
export type AhorroValido = { ok: true; datos: Record<string, unknown>; importe: number } | ReturnType<typeof mal>;

// requiereMotivo: fuera de plazo (después del 30 de noviembre) la contadora escribe por qué autoriza el ahorro.
export function validarAhorro(e: EntradaAhorro, requiereMotivo = false): AhorroValido {
  const persona = s(e.persona).trim();
  if (!UUID.test(persona)) return mal("persona", "Elige al socio de la lista.");
  const vehiculo = s(e.vehiculo).trim();
  if (vehiculo && !UUID.test(vehiculo)) return mal("persona", "Elige de nuevo al socio de la lista.");
  if (!esMoneda(e.moneda)) return mal("moneda", "Elige la moneda.");
  const importe = parsearMonto(s(e.importe));
  if (importe === null || importe <= 0) return mal("importe", "El importe debe ser un monto como 20 o 20,50.");
  if (importe < MIN_IMPORTE) return mal("importe", "El importe mínimo es 0,10.");
  if (importe > MAX_IMPORTE) return mal("importe", "El importe no puede pasar de 999.999,99.");
  const motivo = s(e.motivo).trim();
  if (requiereMotivo && motivo.length < 3) return mal("motivo", "Escribe el motivo de la autorización (al menos 3 letras).");
  if (s(e.motivo).length > 300) return mal("motivo", "El motivo admite hasta 300 caracteres.");
  if (s(e.motivo) && (MALOS.test(s(e.motivo)) || !bienFormado(s(e.motivo)))) return mal("motivo", "El motivo contiene caracteres no permitidos.");
  return { ok: true, importe, datos: { persona_id: persona, ...(vehiculo ? { vehiculo_id: vehiculo } : {}), importe: aBs(importe), moneda: e.moneda, ...(motivo ? { motivo } : {}) } };
}

// ---------------------------------------------------------------- traspasos
export type CajaTraspaso = { codigo: string; nombre: string; tipo: string; moneda: Moneda };
export type EntradaTraspaso = { origen: string; destino: string; importe: string; recibido: string; referencia: string; glosa: string };
export const TRASPASO_VACIO: EntradaTraspaso = { origen: "", destino: "", importe: "", recibido: "", referencia: "", glosa: "" };
export type TraspasoValido = { ok: true; datos: Record<string, unknown>; importe: number; recibido: number | null } | ReturnType<typeof mal>;

// La caja de ahorro no se traspasa: es dinero de terceros en custodia. `cajas` trae solo las que se ofrecen en la pantalla.
export function validarTraspaso(e: EntradaTraspaso, cajas: CajaTraspaso[]): TraspasoValido {
  const o = cajas.find((c) => c.codigo === s(e.origen).trim());
  const d = cajas.find((c) => c.codigo === s(e.destino).trim());
  if (!o) return mal("origen", "Elige la caja de donde sale el dinero.");
  if (!d) return mal("destino", "Elige la caja a donde llega el dinero.");
  if (o.codigo === d.codigo) return mal("destino", "El origen y el destino son la misma caja.");
  const importe = parsearMonto(s(e.importe));
  if (importe === null || importe <= 0) return mal("importe", "El importe debe ser un monto como 500 o 500,50.");
  if (importe < MIN_IMPORTE) return mal("importe", "El importe mínimo es 0,10.");
  if (importe > MAX_IMPORTE) return mal("importe", "El importe no puede pasar de 999.999,99.");
  let recibido: number | null = null;
  if (o.moneda !== d.moneda) {
    recibido = parsearMonto(s(e.recibido));
    if (recibido === null || recibido <= 0) return mal("recibido", `Escribe cuánto se recibe en ${MONEDA_TEXTO[d.moneda]}: las cajas son de distinta moneda.`);
    if (recibido > MAX_IMPORTE) return mal("recibido", "El importe recibido no puede pasar de 999.999,99.");
    if (Math.round(tasaReal(o.moneda, d.moneda, importe, recibido)! * 1e6) === 0) return mal("recibido", "Con esos importes la tasa real sería cero Bs por dólar: revisa los importes.");
  }
  const referencia = s(e.referencia).trim();
  const conBanco = o.tipo === "banco" || d.tipo === "banco";
  if (conBanco && !referencia) return mal("referencia", "Escribe la referencia: el número de la boleta o de la transferencia del banco.");
  if (referencia.length > 200) return mal("referencia", "La referencia admite hasta 200 caracteres.");
  if (MALOS.test(s(e.referencia)) || !bienFormado(s(e.referencia))) return mal("referencia", "La referencia contiene caracteres no permitidos.");
  const glosa = s(e.glosa).trim();
  if (!glosa) return mal("glosa", "Escribe la glosa: para qué es este traspaso.");
  if (glosa.length > 500) return mal("glosa", "La glosa admite hasta 500 caracteres.");
  if (MALOS_GLOSA.test(s(e.glosa)) || !bienFormado(s(e.glosa))) return mal("glosa", "La glosa contiene caracteres no permitidos.");
  return {
    ok: true, importe, recibido,
    datos: { origen: o.codigo, destino: d.codigo, importe: aBs(importe), ...(recibido !== null ? { recibido: aBs(recibido) } : {}), ...(referencia ? { referencia } : {}), glosa },
  };
}

// Una tasa completa, hasta 6 decimales y sin ceros de relleno: 6,96 · 6,965517 · 7.
export const tasaTexto = (v: number | string) => String(Number(Number(v).toFixed(6))).replace(".", ",");

// Tasa real de un cambio en Bs por dólar (solo para mostrarla; la que vale la calcula la base). null si no es un cambio.
export function tasaReal(o: Moneda, d: Moneda, importe: number | null, recibido: number | null): number | null {
  if (o === d || !importe || !recibido) return null;
  const bs = o === "BOB" ? importe : recibido;
  const usd = o === "BOB" ? recibido : importe;
  return bs / usd;
}

// ---------------------------------------------------------------- tipo de cambio (formulario con FormData)
export const FUENTES = { BCB: "Banco Central (BCB)", manual: "Otra fuente" } as const;

// Un decimal con punto o coma, hasta 6 decimales: 6,96 o 6.96. Sin separador de miles (la tasa nunca pasa de 1000).
export function tasa(f: FormData, k: string): number {
  const t = s(f.get(k)).trim().replace(",", ".");
  if (!/^\d{1,4}(\.\d{1,6})?$/.test(t) || Number(t) <= 0 || Number(t) > 1000) throw new Invalida("La tasa debe ser un número como 6,96, mayor que cero y hasta 6 decimales.", k);
  return Number(t);
}

export function fuenteTasa(f: FormData, k: string): keyof typeof FUENTES {
  const v = s(f.get(k));
  if (!Object.hasOwn(FUENTES, v)) throw new Invalida("Elige la fuente de la tasa.", k);
  return v as keyof typeof FUENTES;
}
