import { aBs, formatearMonto, parsearMonto } from "./dinero.ts";
import { s } from "./egresos-entrada.ts";
import { fechaReal } from "./fechas.ts";
import { formatearFecha } from "./buscar.ts";
import { tasaMillonesimas, texto, type Invalido } from "./obligaciones-entrada.ts";
import { UUID } from "./socios-entrada.ts";

// Validación del asiento manual (docs/plan-asiento-manual.md). La misma función corre en el navegador y en el Server Action; la base decide
// las reglas de negocio (cuentas, periodo, persona, fondo). Las líneas viajan como JSON en un campo de texto (envio-pendiente.ts).

// me = dólares; personaNombre solo sirve para mostrar un envío restaurado.
export type Linea = { cuenta: string; debe: string; haber: string; me: string; tc: string; fondo: string; persona: string; personaNombre: string };
export const LINEA_VACIA: Linea = { cuenta: "", debe: "", haber: "", me: "", tc: "", fondo: "", persona: "", personaNombre: "" };
// reservada: cuenta que lleva su detalle en otro apartado; a mano es un asiento extraordinario, que mueve el libro y no el detalle.
export type Reservada = "caja" | "banco" | "sin_alta" | "deuda" | "inventario" | "ahorro";
export type CuentaOpcion = { codigo: string; nombre: string; clase: string; moneda: string; persona: boolean; reservada?: Reservada | null };

export type EntradaAsiento = { fecha: string; glosa: string; respaldo: string; lineas: string };
export const MAX_LINEAS = 100;
export const ponerLineas = (l: Linea[]) => JSON.stringify(l);
export const asientoVacio = (fecha: string): EntradaAsiento => ({ fecha, glosa: "", respaldo: "", lineas: ponerLineas([LINEA_VACIA, LINEA_VACIA]) });

export function leerLineas(t: string): Linea[] | null {
  try {
    const x: unknown = JSON.parse(t);
    const campos = Object.keys(LINEA_VACIA) as (keyof Linea)[];
    if (!Array.isArray(x) || !x.every((l) => campos.every((k) => typeof l?.[k] === "string"))) return null;
    return x.map((l) => Object.fromEntries(campos.map((k) => [k, l[k]])) as Linea);
  } catch {
    return null;
  }
}

// En centavos; lo que todavía no es un importe cuenta cero.
export function totales(lineas: Linea[]) {
  const suma = (k: "debe" | "haber") => lineas.reduce((t, l) => t + (parsearMonto(l[k]) ?? 0), 0);
  const debe = suma("debe"), haber = suma("haber");
  return { debe, haber, diferencia: debe - haber };
}

export const esIngresoOGasto = (c: CuentaOpcion | undefined) => c?.clase === "ingreso" || c?.clase === "gasto";

export type AsientoValido = { ok: true; datos: Record<string, unknown> } | Invalido;
const mal = (campo: string, error: string): Invalido => ({ ok: false, campo, error });

// cuentas: el catálogo del formulario, para avisar antes de enviar. Sin él (servidor) solo se revisa la forma: lo demás lo decide la base.
export function validarAsiento(e: EntradaAsiento, hoy: string, cuentas?: CuentaOpcion[]): AsientoValido {
  const fecha = s(e.fecha);
  if (!fechaReal(fecha) || fecha > hoy) return mal("fecha", "Escribe la fecha del asiento: no puede ser futura.");
  const glosa = texto(e.glosa, "glosa", "Glosa", 500, true);
  if (!glosa.ok) return glosa;
  const respaldo = texto(e.respaldo, "respaldo", "Respaldo", 200, true);
  if (!respaldo.ok) return respaldo;
  const lineas = leerLineas(s(e.lineas));
  if (!lineas || lineas.length < 2 || lineas.length > MAX_LINEAS) return mal("lineas", `El asiento lleva de 2 a ${MAX_LINEAS} líneas.`);

  const salida: Record<string, unknown>[] = [];
  for (const [i, l] of lineas.entries()) {
    const n = i + 1;
    const falta = (campo: string, error: string) => mal(`l${i}-${campo}`, `Línea ${n}: ${error}`);
    if (!/^\d{1,20}$/.test(l.cuenta)) return falta("cuenta", "elige la cuenta.");
    const c = cuentas?.find((x) => x.codigo === l.cuenta);
    if (cuentas && !c) return falta("cuenta", "esa cuenta ya no se puede usar; elige otra.");
    if (l.debe && l.haber) return falta("debe", "lleva Debe o Haber, no los dos.");
    const lado = l.haber ? "haber" : "debe";
    const importe = parsearMonto(l[lado]);
    if (importe === null || importe <= 0) return falta(lado, "escribe el importe en el Debe o en el Haber, como 120 o 120,50.");
    const x: Record<string, unknown> = { cuenta: l.cuenta, [lado]: aBs(importe) };

    if (c && esIngresoOGasto(c) && !l.fondo) return falta("fondo", "elige el fondo.");
    if (l.fondo) {
      if (l.fondo.length > 50) return falta("fondo", "elige el fondo de la lista.");
      x.fondo = l.fondo;
    }
    if (c?.persona && !l.persona) return falta("persona", "elige a la persona de la lista.");
    if (l.persona) {
      if (!UUID.test(l.persona)) return falta("persona", "elige a la persona de la lista.");
      x.persona_id = l.persona;
    }
    if (c?.moneda === "USD" || l.me || l.tc) {
      const me = l.me === "0" ? 0 : parsearMonto(l.me);
      if (me === null) return falta("me", "escribe los dólares de la línea.");
      const tc = tasaMillonesimas(l.tc);
      // La pantalla pone la tasa registrada de la fecha; «sin_tasa» hace que junto al mensaje vaya el enlace para registrarla.
      if (tc === null) return mal("sin_tasa", `Línea ${n}: falta el tipo de cambio del ${formatearFecha(fecha)}.`);
      x.importe_me = aBs(me);
      x.tc = tc / 1_000_000;
      // La tolerancia de la base (0,005 × tasa + 0,01 Bs), en enteros. Con 0 dólares (ajuste solo en Bs) no hay conversión que comparar.
      if (me && Math.abs(importe * 1_000_000 - me * tc) > 0.5 * tc + 1_000_000)
        return falta(lado, `USD ${formatearMonto(me)} a ${(tc / 1_000_000).toLocaleString("es-BO", { minimumFractionDigits: 2, maximumFractionDigits: 6 })} son Bs ${formatearMonto(Math.round((me * tc) / 1_000_000))}.`);
    }
    salida.push(x);
  }
  const t = totales(lineas);
  if (t.diferencia !== 0) return mal("lineas", "El Debe y el Haber no cuadran: corrige la diferencia antes de guardar.");
  return { ok: true, datos: { fecha, glosa: glosa.v, respaldo: respaldo.v, lineas: salida } };
}
