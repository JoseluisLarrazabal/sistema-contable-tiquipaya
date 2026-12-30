import { aBs, parsearMonto, equivalenteBs } from "./dinero.ts";
import { bienFormado, colapsar, MALOS, MAX_IMPORTE, MIN_IMPORTE, s } from "./egresos-entrada.ts";
import { formatearFecha } from "./buscar.ts";
import { fechaReal, hoyIso } from "./fechas.ts";
import { validarPeriodo } from "./reportes.ts";
import { UUID } from "./socios-entrada.ts";
import { esMoneda, type Moneda } from "./tesoreria-entrada.ts";
import type { LineaRegla } from "./conceptos.ts";

// Validación de las pantallas de cuentas por cobrar y por pagar (docs/plan-obligaciones.md). La misma función corre en el navegador (aviso temprano)
// y en el Server Action (frontera de confianza); la base decide las reglas de negocio (saldo, cuenta, caja, tasa, rol).
// Los campos son todos texto: así la pantalla puede guardar un envío sin respuesta tal cual (envio-pendiente.ts).

export type Tipo = "cobrar" | "pagar";
export const TIPOS: Record<Tipo, { titulo: string; verbo: string; movimiento: string }> = {
  cobrar: { titulo: "Por cobrar", verbo: "Cobrar", movimiento: "Cobro" },
  pagar: { titulo: "Por pagar", verbo: "Pagar", movimiento: "Pago" },
};
export const ESTADOS: Record<string, string> = { pendiente: "Pendiente", parcial: "Parcial", vencida: "Vencida", pagada: "Pagada", anulada: "Anulada" };

export type Caso = "entregado" | "recibido" | "reconocida" | "plan" | "compra" | "anterior";
// `clases`: qué cuentas sirven de contrapartida en los casos sin efectivo (plan, «Cómo nace una deuda»).
export const CASOS: Record<Caso, { titulo: string; ayuda: string; tipo: Tipo | null; efectivo: boolean; clases: string[] }> = {
  entregado: { titulo: "Préstamo o anticipo entregado", ayuda: "Sale dinero de la caja. También el dinero que alguien lleva y debe rendir.", tipo: "cobrar", efectivo: true, clases: [] },
  recibido: { titulo: "Garantía o préstamo recibido", ayuda: "Entra dinero a la caja y queda por devolver: no es un ingreso.", tipo: "pagar", efectivo: true, clases: [] },
  reconocida: { titulo: "Deuda reconocida", ayuda: "Cuota, multa o alquiler que nos deben. No se mueve dinero.", tipo: "cobrar", efectivo: false, clases: ["ingreso"] },
  plan: { titulo: "Plan de pagos (amortización)", ayuda: "Una multa u otro cobro que nos pagarán en cuotas. Las hojas y frecuencias atrasadas no van aquí: se cobran en «Cobrar», y no son deuda hasta que se pagan.", tipo: "cobrar", efectivo: false, clases: ["ingreso"] },
  compra: { titulo: "Compra o servicio a crédito", ayuda: "Lo recibimos y todavía no se pagó. No se mueve dinero.", tipo: "pagar", efectivo: false, clases: ["gasto", "activo"] },
  anterior: { titulo: "Deuda anterior al sistema", ayuda: "Ya existía antes: se carga solo lo que falta. No se mueve dinero.", tipo: null, efectivo: false, clases: ["patrimonio"] },
};
export const esCaso = (c: unknown): c is Caso => typeof c === "string" && Object.hasOwn(CASOS, c);
export const esTipo = (t: unknown): t is Tipo => t === "cobrar" || t === "pagar";
export const tipoDe = (caso: string, tipoAnterior: string): Tipo | null => (esCaso(caso) ? (CASOS[caso].tipo ?? (esTipo(tipoAnterior) ? tipoAnterior : null)) : null);

export type Invalido = { ok: false; campo: string; error: string };
const mal = (campo: string, error: string): Invalido => ({ ok: false, campo, error });
const MAX_SIN_EFECTIVO = 99_999_999_999; // Bs 999.999.999,99: sin recibo no hay que escribirlo en letras
const CUENTA = /^\d{1,20}$/;

// "1234,50" (sin separador de miles): lo que parsearMonto vuelve a leer.
export const textoMonto = (c: number) => `${Math.floor(c / 100)},${String(c % 100).padStart(2, "0")}`;

// Texto de una línea, como lo deja app.obl_texto. MALOS se prueba antes de colapsar: trim() de JS también se come U+FEFF.
export function texto(v: unknown, campo: string, nombre: string, max: number, obligatorio = false): { ok: true; v: string } | Invalido {
  const crudo = s(v);
  if (MALOS.test(crudo.replace(/[ \t\n\v\f\r]+/g, " ")) || !bienFormado(crudo)) return mal(campo, `${nombre}: contiene caracteres no permitidos.`);
  const t = colapsar(crudo);
  if (!t && obligatorio) return mal(campo, `${nombre}: es obligatorio.`);
  if ([...t].length > max) return mal(campo, `${nombre}: admite hasta ${max} caracteres.`);
  return { ok: true, v: t };
}

function monto(v: unknown, campo: string, min: number, max: number): { ok: true; c: number } | Invalido {
  const c = parsearMonto(s(v));
  if (c === null || c <= 0) return mal(campo, "El importe debe ser un monto como 120, 120,50 o 1.234,00.");
  if (c < min) return mal(campo, "El importe mínimo es 0,10: el comprobante no podría escribirlo en letras.");
  if (c > max) return mal(campo, max === MAX_IMPORTE ? "El importe no puede pasar de 999.999,99: el comprobante no podría escribirlo en letras." : "El importe es demasiado grande.");
  return { ok: true, c };
}

// ---------------------------------------------------------------- cuotas
export type Cuota = { vencimiento: string; importe: string };

export function leerCuotas(t: string): Cuota[] | null {
  try {
    const x: unknown = JSON.parse(t);
    if (!Array.isArray(x) || !x.every((c) => typeof c?.vencimiento === "string" && typeof c?.importe === "string")) return null;
    return x.map((c) => ({ vencimiento: c.vencimiento, importe: c.importe }));
  } catch {
    return null;
  }
}

// El mismo día de cada mes; si el mes no lo tiene, el último (31-ene -> 28-feb -> 31-mar). Se cuenta desde la primera fecha, no encadenado.
function sumarMeses(iso: string, n: number): string {
  const [a, m, d] = iso.split("-").map(Number);
  const fin = new Date(Date.UTC(a, m - 1 + n + 1, 0));
  return new Date(Date.UTC(a, m - 1 + n, Math.min(d, fin.getUTCDate()))).toISOString().slice(0, 10);
}

// El mismo tope está en app.obl_cuotas.
export const MAX_CUOTAS = 100;

// N cuotas mensuales iguales con el resto en la última. null si no se puede (fecha inválida, N fuera de 1..MAX_CUOTAS o menos de un centavo por cuota).
export function repartirCuotas(importe: number, n: number, primera: string): Cuota[] | null {
  if (!Number.isInteger(n) || n < 1 || n > MAX_CUOTAS || !fechaReal(primera)) return null;
  const base = Math.floor(importe / n);
  if (base < 1) return null;
  return Array.from({ length: n }, (_, i) => ({ vencimiento: sumarMeses(primera, i), importe: textoMonto(i === n - 1 ? importe - base * (n - 1) : base) }));
}

// ---------------------------------------------------------------- deuda nueva
export type EntradaDeuda = {
  caso: string;
  tipo: string; // solo lo decide la persona en «deuda anterior»
  persona: string;
  vehiculo: string;
  cuenta: string;
  caja: string; // con efectivo
  moneda: string; // sin efectivo
  contrapartida: string;
  fondo: string;
  importe: string;
  fecha: string; // sin efectivo: se envía siempre la que se ve
  tasa_pactada: string; // la tasa de la deuda: obligatoria en dólares, solo en dólares
  confirmada?: string; // la tasa rara que la persona confirmó; no se envía a la base
  descripcion: string;
  respaldo: string;
  vencimiento: string;
  cuotas: string; // "" = un solo vencimiento; si no, JSON de Cuota[]
};
export const DEUDA_VACIA: EntradaDeuda = { caso: "", tipo: "cobrar", persona: "", vehiculo: "", cuenta: "", caja: "", moneda: "BOB", contrapartida: "", fondo: "", importe: "", fecha: "", tasa_pactada: "", descripcion: "", respaldo: "", vencimiento: "", cuotas: "", confirmada: "" };

export type DeudaValida = { ok: true; datos: Record<string, unknown>; importe: number; efectivo: boolean } | Invalido;

// monedaCaja: la sabe solo la pantalla; con dinero, el servidor no la recibe y la tasa la exige la base.
export function validarDeuda(e: EntradaDeuda, hoy: string, monedaCaja?: string): DeudaValida {
  if (!esCaso(e.caso)) return mal("caso", "Elige primero qué caso es.");
  const { efectivo } = CASOS[e.caso];
  const tipo = tipoDe(e.caso, e.tipo);
  if (!tipo) return mal("tipo", "Elige si nos deben o si debemos.");
  const persona = s(e.persona);
  if (!UUID.test(persona)) return mal("persona", "Elige a la persona de la lista.");
  const vehiculo = s(e.vehiculo);
  if (vehiculo && !UUID.test(vehiculo)) return mal("persona", "Elige de nuevo a la persona.");
  const caja = s(e.caja);
  if (efectivo && (!caja || caja.length > 20)) return mal("caja", "Elige la caja.");
  if (!efectivo && !esMoneda(e.moneda)) return mal("moneda", "Elige la moneda.");
  const cuenta = s(e.cuenta);
  if (!CUENTA.test(cuenta)) return mal("cuenta", "Elige la cuenta donde queda la deuda.");
  const contrapartida = s(e.contrapartida);
  if (!efectivo && !CUENTA.test(contrapartida)) return mal("contrapartida", "Elige la cuenta de contrapartida.");
  const fondo = s(e.fondo);
  if (fondo.length > 50) return mal("fondo", "Elige el fondo de la lista.");
  const imp = efectivo ? monto(e.importe, "importe", MIN_IMPORTE, MAX_IMPORTE) : monto(e.importe, "importe", 1, MAX_SIN_EFECTIVO);
  if (!imp.ok) return imp;
  const fecha = s(e.fecha);
  if (!efectivo && (!fechaReal(fecha) || fecha > hoy)) return mal("fecha", "Escribe la fecha de la deuda: no puede ser futura.");
  const pactada = e.tasa_pactada ? tasaMillonesimas(e.tasa_pactada) : null;
  if (pactada === null && (e.tasa_pactada || (efectivo ? monedaCaja : e.moneda) === "USD")) return mal("tasa_pactada", "Escribe la tasa de la deuda: Bs por dólar, como 11,68 (hasta 6 decimales).");
  const desc = texto(e.descripcion, "descripcion", "Descripción", 500, true);
  if (!desc.ok) return desc;
  const resp = texto(e.respaldo, "respaldo", "Respaldo", 200);
  if (!resp.ok) return resp;

  let plazo: Record<string, unknown> = {};
  if (e.cuotas) {
    const lista = leerCuotas(e.cuotas);
    if (!lista || lista.length < 1 || lista.length > MAX_CUOTAS) return mal("cuotas", `El plan debe tener de 1 a ${MAX_CUOTAS} cuotas.`);
    let suma = 0, anterior = "";
    const cuotas: Record<string, unknown>[] = [];
    for (const [i, c] of lista.entries()) {
      const v = parsearMonto(c.importe);
      if (v === null || v <= 0) return mal("cuotas", `Cuota ${i + 1}: escribe un importe mayor que cero.`);
      if (c.vencimiento ? !fechaReal(c.vencimiento) : lista.length > 1) return mal("cuotas", `Cuota ${i + 1}: escribe su vencimiento.`);
      if (c.vencimiento && c.vencimiento < anterior) return mal("cuotas", `Cuota ${i + 1}: vence antes que la anterior.`);
      anterior = c.vencimiento;
      suma += v;
      cuotas.push({ ...(c.vencimiento ? { vencimiento: c.vencimiento } : {}), importe: aBs(v) });
    }
    if (suma !== imp.c) return mal("cuotas", "Las cuotas deben sumar exactamente el importe de la deuda.");
    plazo = { cuotas };
  } else if (e.vencimiento) {
    if (!fechaReal(e.vencimiento)) return mal("vencimiento", "La fecha de vencimiento no es válida.");
    plazo = { vencimiento: e.vencimiento };
  }

  return {
    ok: true, efectivo, importe: imp.c,
    datos: {
      tipo, persona_id: persona, ...(vehiculo ? { vehiculo_id: vehiculo } : {}), cuenta,
      ...(efectivo ? { caja } : { contrapartida: { cuenta: contrapartida, ...(fondo ? { fondo } : {}) }, moneda: e.moneda, fecha }),
      importe: aBs(imp.c), ...(pactada !== null ? { tasa_pactada: pactada / 1_000_000 } : {}), descripcion: desc.v, ...(resp.v ? { respaldo: resp.v } : {}), ...plazo,
    },
  };
}

// ---------------------------------------------------------------- cobrar o pagar
// Bs por dólar con hasta 6 decimales -> millonésimas enteras; null si no sirve.
export function tasaMillonesimas(t: string): number | null {
  const m = /^(\d{1,4})(?:[.,](\d{1,6}))?$/.exec(t.trim());
  if (!m) return null;
  const n = Number(m[1]) * 1_000_000 + Number((m[2] ?? "").padEnd(6, "0"));
  return n > 0 && n <= 1_000_000_000 ? n : null;
}

// Cobrar en Bs una deuda en dólares: cuántos centavos de dólar baja la deuda. Repite la regla de cobrar_pagar_obligacion con enteros:
// round(importe / tc_real, 2), y si el importe cubre el saldo dentro de 0,005 × tc_real + 0,01 Bs, se aplica todo («saldar»). Solo informativo.
export function aplicadoUsd(importe: number, tasa: number, saldo: number): number {
  const i = BigInt(importe) * BigInt(1_000_000), t = BigInt(tasa), m = BigInt(saldo);
  const dif = i - m * t;
  if (BigInt(2) * (dif < 0 ? -dif : dif) <= t + BigInt(2_000_000)) return saldo;
  return Number((BigInt(2) * i + t) / (BigInt(2) * t));
}
// Los Bs que saldan un saldo en dólares a esa tasa.
export const bsParaSaldar = (saldo: number, tasa: number) => Number((BigInt(2) * BigInt(saldo) * BigInt(tasa) + BigInt(1_000_000)) / BigInt(2_000_000));

// Fuera de la mitad al doble de la de referencia: casi siempre un error de tecla. `usada` en millonésimas.
export function tasaAbsurda(usada: number, referencia: number) {
  const ref = Math.round(referencia * 1_000_000);
  return usada * 2 < ref || usada > ref * 2;
}

// Deuda nueva con dólares en efectivo: la caja va a la tasa contable y la deuda a la suya. Centavos de Bs; positivo es ganancia y negativo pérdida.
export const diferenciaAlCrear = (tipo: Tipo, importe: number, tasaDeuda: number, tasaCaja: number) =>
  (tipo === "cobrar" ? 1 : -1) * (equivalenteBs(importe, tasaDeuda) - equivalenteBs(importe, tasaCaja));

// Tasa usada a más de 5 % de la de la deuda (`contable`): casi siempre es un error de tecla (0,696 por 6,96) que daría la deuda por saldada con una fracción.
// Devuelve cuánto valdría en Bs, a la tasa de la deuda, lo que baja la deuda; null si no hay que preguntar.
export function desvioDeTasa(importe: number, usada: number, contable: number | null, saldo: number): { aContable: number; porcentaje: number } | null {
  if (contable === null) return null;
  const ref = Math.round(contable * 1_000_000);
  if (ref <= 0 || Math.abs(usada - ref) * 20 <= ref) return null;
  const usd = aplicadoUsd(importe, usada, saldo);
  return { aContable: Number((BigInt(2) * BigInt(usd) * BigInt(ref) + BigInt(1_000_000)) / BigInt(2_000_000)), porcentaje: (Math.abs(usada - ref) * 100) / ref };
}

// La tasa a la que está una deuda en dólares: la escrita al registrarla; si no tiene (carga inicial), la de su valor en libros.
export const tasaDeDeuda = (pactada: number | null, saldo: number, saldoBs: number) =>
  pactada !== null ? Number(pactada) : saldo > 0 ? Math.round((saldoBs / saldo) * 1_000_000) / 1_000_000 : null;

// Punto 14 del plan: misma moneda, o una deuda en dólares con una caja en Bs. Las cajas que llegan son las de ingresos (y el banco al pagar).
export const cajaSirve = (deuda: Moneda, caja: Moneda) => caja === deuda || (deuda === "USD" && caja === "BOB");

export type EntradaPago = { obligacion: string; caja: string; importe: string; tc_real: string; a_nombre_de: string; glosa: string; confirmada: string;
  ret_importe: string; ret_cuenta: string; ret_fondo: string; ret_motivo: string; // lo que se retiene al devolver (garantías)
  nueva_fecha: string; // para el saldo de una deuda de una sola fecha
  respaldo: string }; // número del cheque o de la transferencia, si se paga desde el banco
export const PAGO_VACIO: EntradaPago = { obligacion: "", caja: "", importe: "", tc_real: "", a_nombre_de: "", glosa: "", confirmada: "", ret_importe: "", ret_cuenta: "", ret_fondo: "", ret_motivo: "", nueva_fecha: "", respaldo: "" };
// Lo confirmado es esto y no otra cosa: cambiar la caja, el importe o la tasa vuelve a preguntar.
export const firmaPago = (e: EntradaPago) => `${e.caja}|${e.importe}|${e.tc_real}`;
// Lo que la pantalla sabe y sirve para avisar antes; el servidor no lo recibe (lo comprueba la base).
export type ContextoPago = { tipo: Tipo; moneda: Moneda; saldo: number; monedaCaja: Moneda | null; hoy: string; banco?: boolean; tasaDeuda?: number | null };
export type PagoValido = { ok: true; datos: Record<string, unknown>; importe: number; aplicado: number | null } | Invalido;

export function validarPago(e: EntradaPago, ctx?: ContextoPago): PagoValido {
  if (!UUID.test(s(e.obligacion))) return mal("caja", "Recarga la página e intenta de nuevo.");
  const caja = s(e.caja);
  if (!caja || caja.length > 20 || (ctx && (!ctx.monedaCaja || !cajaSirve(ctx.moneda, ctx.monedaCaja)))) return mal("caja", "Elige la caja.");
  const imp = monto(e.importe, "importe", MIN_IMPORTE, MAX_IMPORTE);
  if (!imp.ok) return imp;
  const conTasa = ctx?.moneda === "USD" && ctx.monedaCaja === "BOB";
  const tasa = e.tc_real ? tasaMillonesimas(e.tc_real) : null;
  if (e.tc_real ? tasa === null : conTasa) return mal("tc_real", "Escribe la tasa usada: Bs por dólar, como 11,68 (hasta 6 decimales).");
  if (conTasa && ctx?.tasaDeuda != null && tasaAbsurda(tasa!, ctx.tasaDeuda)) return mal("tc_real", "La tasa se aleja demasiado de la de la deuda: se admite de la mitad al doble. Revisa que esté bien escrita.");
  // Los otros campos sin importe también cuentan: que no se pierda una retención a medio escribir.
  let retencion: { importe: number; cuenta: string; fondo: string; motivo: string } | null = null, retenido = 0;
  if (s(e.ret_importe) || s(e.ret_cuenta) || s(e.ret_fondo) || s(e.ret_motivo)) {
    const r = monto(e.ret_importe, "ret_importe", 1, MAX_IMPORTE);
    if (!r.ok) return r;
    if (!CUENTA.test(s(e.ret_cuenta))) return mal("ret_cuenta", "Elige la cuenta del ingreso.");
    if (!s(e.ret_fondo) || s(e.ret_fondo).length > 50) return mal("ret_fondo", "Elige el fondo.");
    const motivo = texto(e.ret_motivo, "ret_motivo", "Motivo", 200, true);
    if (!motivo.ok) return motivo;
    retenido = r.c;
    retencion = { importe: aBs(r.c), cuenta: s(e.ret_cuenta), fondo: s(e.ret_fondo), motivo: motivo.v };
  }
  let aplicado: number | null = null;
  if (ctx) {
    aplicado = conTasa ? aplicadoUsd(imp.c, tasa!, ctx.saldo) : imp.c + retenido;
    if (aplicado <= 0) return mal("importe", "El importe es demasiado pequeño para bajar la deuda.");
    if (aplicado > ctx.saldo) return mal("importe", retenido ? "Lo que se entrega más lo retenido supera el saldo." : "El importe supera el saldo de la deuda.");
    if (ctx.moneda === "BOB" && ctx.saldo > aplicado && ctx.saldo - aplicado < 10) return mal("importe", "Quedaría un resto que no cabe en un recibo: paga todo o deja al menos Bs 0,10.");
  }
  const nueva = s(e.nueva_fecha);
  if (nueva && !fechaReal(nueva)) return mal("nueva_fecha", "Escribe una fecha válida.");
  if (nueva && ctx && nueva < ctx.hoy) return mal("nueva_fecha", "La nueva fecha no puede ser anterior a hoy.");
  if (nueva && ctx && aplicado === ctx.saldo) return mal("nueva_fecha", "Con este importe la deuda queda saldada: deja la nueva fecha vacía.");
  const nombre = texto(e.a_nombre_de, "a_nombre_de", "Nombre", 200);
  if (!nombre.ok) return nombre;
  const glosa = texto(e.glosa, "glosa", "Glosa", 500);
  if (!glosa.ok) return glosa;
  const respaldo = texto(e.respaldo, "respaldo", "Cheque o transferencia", 200);
  if (!respaldo.ok) return respaldo;
  if (ctx?.banco && !/[0-9]/.test(respaldo.v)) return mal("respaldo", "Escribe el número del cheque o de la transferencia.");
  return {
    ok: true, importe: imp.c, aplicado,
    datos: { obligacion_id: e.obligacion, caja, importe: aBs(imp.c), ...(tasa !== null ? { tc_real: tasa / 1_000_000 } : {}), ...(nombre.v ? { a_nombre_de: nombre.v } : {}), ...(glosa.v ? { glosa: glosa.v } : {}), ...(retencion ? { retencion } : {}), ...(nueva ? { nueva_fecha: nueva } : {}), ...(respaldo.v ? { respaldo: respaldo.v } : {}) },
  };
}

// ---------------------------------------------------------------- rendir
export type LineaRendicion = { cuenta: string; fondo: string; importe: string; comprobante: string };
export const LINEA_VACIA: LineaRendicion = { cuenta: "", fondo: "", importe: "", comprobante: "" };
export type EntradaRendicion = { obligacion: string; glosa: string; lineas: string }; // lineas: JSON de LineaRendicion[]
export const RENDICION_VACIA: EntradaRendicion = { obligacion: "", glosa: "", lineas: JSON.stringify([LINEA_VACIA]) };

export function leerLineas(t: string): LineaRendicion[] | null {
  try {
    const x: unknown = JSON.parse(t);
    if (!Array.isArray(x) || !x.every((l) => ["cuenta", "fondo", "importe", "comprobante"].every((k) => typeof l?.[k] === "string"))) return null;
    return x.map((l) => ({ cuenta: l.cuenta, fondo: l.fondo, importe: l.importe, comprobante: l.comprobante }));
  } catch {
    return null;
  }
}

export type RendicionValida = { ok: true; datos: Record<string, unknown>; total: number } | Invalido;

export function validarRendicion(e: EntradaRendicion, ctx?: { saldo: number }): RendicionValida {
  if (!UUID.test(s(e.obligacion))) return mal("lineas", "Recarga la página e intenta de nuevo.");
  const lista = leerLineas(s(e.lineas));
  if (!lista || lista.length < 1 || lista.length > 50) return mal("lineas", "Agrega de 1 a 50 líneas.");
  let total = 0;
  const lineas: Record<string, unknown>[] = [];
  for (const [i, l] of lista.entries()) {
    const campo = (k: string) => `l${i}-${k}`;
    if (!CUENTA.test(l.cuenta)) return mal(campo("cuenta"), `Línea ${i + 1}: elige la cuenta.`);
    if (l.fondo.length > 50) return mal(campo("fondo"), `Línea ${i + 1}: elige el fondo de la lista.`);
    const imp = monto(l.importe, campo("importe"), 1, MAX_SIN_EFECTIVO);
    if (!imp.ok) return mal(imp.campo, `Línea ${i + 1}: ${imp.error}`);
    const comp = texto(l.comprobante, campo("comprobante"), `Línea ${i + 1}, comprobante`, 200, true);
    if (!comp.ok) return comp;
    total += imp.c;
    lineas.push({ cuenta: l.cuenta, ...(l.fondo ? { fondo: l.fondo } : {}), importe: aBs(imp.c), comprobante: comp.v });
  }
  if (ctx && total > ctx.saldo) return mal("lineas", "Las líneas suman más que el saldo. Lo gastado de más se registra aparte, como egreso.");
  const glosa = texto(e.glosa, "glosa", "Glosa", 400);
  if (!glosa.ok) return glosa;
  return { ok: true, total, datos: { obligacion_id: e.obligacion, clase: "rendicion", ...(glosa.v ? { glosa: glosa.v } : {}), lineas } };
}

export function validarMotivo(m: unknown): { ok: true; v: string } | Invalido {
  const t = texto(m, "motivo", "Motivo", 300);
  if (!t.ok) return t;
  return [...t.v].length < 5 ? mal("motivo", "Escribe el motivo de la anulación (de 5 a 300 letras).") : t;
}

// ---------------------------------------------------------------- pasar el saldo a otra cuenta o a otra persona
export type EntradaReclas = { obligacion: string; cuenta: string; persona: string; motivo: string; respaldo: string; saldo: string }; // cuenta o persona vacías: quedan como están; saldo: el que se vio al enviar
export const RECLAS_VACIA: EntradaReclas = { obligacion: "", cuenta: "", persona: "", motivo: "", respaldo: "", saldo: "" };

export function validarReclas(e: EntradaReclas): { ok: true; datos: Record<string, unknown> } | Invalido {
  if (!e || !UUID.test(s(e.obligacion))) return mal("falla", "Recarga la página e intenta de nuevo.");
  if (!s(e.cuenta) && !s(e.persona)) return mal("cuenta", "Elige otra cuenta u otra persona.");
  if (s(e.cuenta) && !CUENTA.test(s(e.cuenta))) return mal("cuenta", "Elige la cuenta de la lista.");
  if (s(e.persona) && !UUID.test(s(e.persona))) return mal("persona", "Elige de nuevo a la persona.");
  const motivo = texto(e.motivo, "motivo", "Motivo", 200, true);
  if (!motivo.ok) return motivo;
  const respaldo = texto(e.respaldo, "respaldo", "Respaldo", 200, true);
  if (!respaldo.ok) return respaldo;
  return { ok: true, datos: { obligacion_id: e.obligacion, ...(s(e.cuenta) ? { cuenta: e.cuenta } : {}), ...(s(e.persona) ? { persona_id: e.persona } : {}), motivo: motivo.v, respaldo: respaldo.v, ...(Number(e.saldo) > 0 ? { saldo: Number(e.saldo) } : {}) } };
}

// ---------------------------------------------------------------- filtros de /cuentas (en la URL)
// planes: solo los planes de pago (deudas por cobrar en más de una cuota).
export type Filtros = { tipo: Tipo; persona?: string; estado?: string; cuenta?: string; desde?: string; hasta?: string; planes?: boolean; errores: string[] };

export function leerFiltros(q: Record<string, string | string[] | undefined>, hoy = hoyIso()): Filtros {
  const uno = (k: string) => (typeof q[k] === "string" && q[k] !== "" ? (q[k] as string) : undefined);
  const tipo = uno("tipo"), persona = uno("persona"), estado = uno("estado"), cuenta = uno("cuenta"), desde = uno("desde"), hasta = uno("hasta");
  const errores: string[] = [];
  if (tipo && !esTipo(tipo)) errores.push("La pestaña pedida no existe: se muestra «Por cobrar».");
  if (persona && !UUID.test(persona)) errores.push("El filtro por persona no es válido y no se aplicó.");
  if (estado && !Object.hasOwn(ESTADOS, estado)) errores.push("El filtro por estado no es válido y no se aplicó.");
  if (cuenta && !CUENTA.test(cuenta)) errores.push("El filtro por cuenta no es válido y no se aplicó.");
  // Los dos extremos son opcionales: sin «Desde» no hay piso, sin «Hasta» llega a hoy. Sin tope de días: una deuda puede ser de años atrás.
  const periodo = desde || hasta ? validarPeriodo(desde ?? "1900-01-01", hasta ?? hoy, hoy, Infinity) : null;
  if (periodo && !periodo.ok) errores.push(`${periodo.mensaje} No se filtró por fecha.`);
  return { tipo: esTipo(tipo) ? tipo : "cobrar", persona: persona && UUID.test(persona) ? persona : undefined, estado: estado && Object.hasOwn(ESTADOS, estado) ? estado : undefined, cuenta: cuenta && CUENTA.test(cuenta) ? cuenta : undefined,
    ...(periodo?.ok ? { desde: desde && periodo.desde, hasta: periodo.hasta } : {}), ...(uno("planes") === "si" && tipo !== "pagar" ? { planes: true } : {}), errores };
}

export function rutaCuentas(f: Omit<Filtros, "errores">): string {
  const q = new URLSearchParams({ tipo: f.tipo });
  for (const k of ["persona", "estado", "cuenta", "desde", "hasta"] as const) if (f[k]) q.set(k, f[k]);
  if (f.planes) q.set("planes", "si");
  return `/cuentas?${q}`;
}

// Lo que se le pide a lista_obligaciones: la pantalla y el Excel filtran igual.
export const filtrosRpc = ({ tipo, persona, estado, cuenta, desde, hasta, planes }: Filtros) =>
  ({ tipo, ...(persona ? { persona_id: persona } : {}), ...(estado ? { estado } : {}), ...(cuenta ? { cuenta } : {}), ...(desde ? { desde } : {}), ...(hasta ? { hasta } : {}), ...(planes ? { planes } : {}) });

// «Del … al …», como se imprime; vacío si no se filtra por fecha.
export const textoPeriodo = ({ desde, hasta }: Pick<Filtros, "desde" | "hasta">) =>
  !hasta ? "" : desde ? `Del ${formatearFecha(desde)} al ${formatearFecha(hasta)}` : `Hasta el ${formatearFecha(hasta)}`;

// ---------------------------------------------------------------- regla de los dos conceptos (/configuracion/deudas)
export function lineasDeDeuda(sentido: "entrada" | "salida", ganancia: string, perdida: string) {
  const [dinero, deuda] = sentido === "entrada" ? ["debe", "haber"] : ["haber", "debe"];
  return [
    { lado: dinero, caja: "origen", importe: "total" },
    { lado: deuda, importe: "obligacion" },
    { lado: "haber", cuenta: ganancia, importe: "diferencia_cambio" },
    { lado: "debe", cuenta: perdida, importe: "diferencia_cambio" },
  ];
}

// Regla de los traspasos entre cajas y bancos (/configuracion/traspasos).
export function lineasDeTraspaso(ganancia: string, perdida: string) {
  return [
    { lado: "debe", caja: "destino", importe: "destino" },
    { lado: "haber", caja: "origen", importe: "total" },
    { lado: "haber", cuenta: ganancia, importe: "diferencia_cambio" },
    { lado: "debe", cuenta: perdida, importe: "diferencia_cambio" },
  ];
}

// Las cuentas de diferencia de cambio de una regla de deuda (o de traspasos, con «destino»), o null si la regla no lo es.
export function cuentasDeDiferencia(lineas: Pick<LineaRegla, "lado" | "importe" | "cuenta_codigo">[], propia: "obligacion" | "destino" = "obligacion"): { ganancia: string; perdida: string } | null {
  const de = (lado: string) => lineas.find((l) => l.importe === "diferencia_cambio" && l.lado === lado)?.cuenta_codigo;
  const ganancia = de("haber"), perdida = de("debe");
  return ganancia && perdida && lineas.some((l) => l.importe === propia) ? { ganancia, perdida } : null;
}
