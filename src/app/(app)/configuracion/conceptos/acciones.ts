"use server";

import { crearAccion } from "@/lib/accion";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { codigo, cuenta, Invalida, texto } from "@/lib/configuracion-entrada";
import { formatearFecha } from "@/lib/buscar";
import { parsearMonto } from "@/lib/dinero";
import { exigirReparto, leerReparto, NATURALEZAS, precioEn, REQUISITOS, rolesDeCobradores, SOLO_LIBRES, traducir, USOS, VENDIBLES, type Requisito } from "@/lib/conceptos";
import { concepto, tarifas } from "../datos";

const accion = crearAccion("conceptos", "/configuracion", "CON", "ADM");
// Solo CON cambia precios (lo exige la base); aquí se corta antes.
const accionCon = crearAccion("conceptos", "/configuracion", "CON");

const marca = (f: FormData, k: string) => f.get(k) === "si";
const crudo = (f: FormData, k: string) => (typeof f.get(k) === "string" ? (f.get(k) as string).trim() : "");

// El monto fijo del alta: vacío = importe libre (null).
function montoFijo(f: FormData): number | null {
  const v = crudo(f, "precio");
  if (!v) return null;
  const cent = parsearMonto(v);
  if (cent === null || cent <= 0) throw new Invalida("Monto fijo: escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 90, 90,50 o 1.234,00), o déjalo vacío.", "precio");
  return cent / 100;
}

// Fecha desde la que rige un precio o una regla: puede ser futura (un precio de mañana), nunca vacía.
function desde(f: FormData, k: string): string {
  const v = crudo(f, k);
  if (!fechaReal(v)) throw new Invalida("Rige desde: escribe una fecha válida.", k);
  return v;
}

async function conCampo<T>(campo: string, hacer: () => Promise<T>): Promise<T> {
  try {
    return await hacer();
  } catch (e) {
    throw e instanceof Invalida ? traducir(e, campo) : e;
  }
}

export const guardarConcepto = accion(async (f, rpc) => {
  // Mayúsculas solo en el alta: al editar se respeta el código tal como está guardado.
  const nuevo = marca(f, "nuevo");
  const cod = nuevo ? codigo(f, "codigo").toUpperCase() : codigo(f, "codigo");
  const nombre = texto(f, "nombre", "Nombre", 80, true)!;
  const naturaleza = crudo(f, "naturaleza");
  if (!Object.hasOwn(NATURALEZAS, naturaleza)) throw new Invalida("Elige el tipo de concepto.", "naturaleza");
  const serie = crudo(f, "serie");
  if (!serie) throw new Invalida("Elige la serie de los recibos.", "serie");
  // El alta de Contabilidad no pregunta «Cómo se cobra»: con monto es precio fijo, vacío es libre.
  const conMonto = nuevo && f.has("precio");
  const monto = conMonto ? montoFijo(f) : null;
  const libre = conMonto ? monto === null : crudo(f, "cobro") === "libre";
  if (!libre && SOLO_LIBRES.includes(naturaleza)) {
    throw new Invalida(`Este tipo de concepto no lleva precio fijo: el importe lo pone quien registra. ${conMonto ? "Deja vacío el monto fijo." : "Elige «Importe libre»."}`, conMonto ? "precio" : "cobro");
  }
  // Quién cobra: una de las tres opciones, o «conservar» los roles que ya tiene (también si no es ninguna de las tres). Al crear, Contabilidad y Administración.
  const quien = crudo(f, "quien");
  const actual = nuevo ? null : (await concepto(cod))?.roles_habilitados ?? null;
  const roles = rolesDeCobradores(quien, actual);
  // 10016 (reposición de material) es el único importe libre que cobra la ventanilla; la base lo vuelve a exigir.
  if (roles.includes("AUX") && ((libre && cod !== "10016") || !VENDIBLES.includes(naturaleza))) {
    throw new Invalida("La ventanilla solo cobra ingresos o materiales con precio fijo. Elige otra opción en «Quién puede cobrarlo».", "quien");
  }
  const datos = {
    p_codigo: cod, p_nombre: nombre, p_naturaleza: naturaleza, p_serie: serie, p_fondo: crudo(f, "fondo") || null,
    p_exige_persona: marca(f, "exige_persona"), p_activo: marca(f, "activo"), p_roles: roles, p_precio_estable: !libre && marca(f, "estable"),
  };
  await conCampo("codigo", () => monto === null
    ? rpc("guardar_concepto", { ...datos, p_importe_libre: libre, p_crear: nuevo })
    : rpc("crear_concepto_con_precio", { ...datos, p_precio: monto }));
  return !nuevo ? { ok: "Concepto guardado." } : { ok: "Concepto creado.", ir: `/configuracion/conceptos/${encodeURIComponent(cod)}` };
});

export const guardarPrecio = accionCon(async (f, rpc) => {
  const cod = codigo(f, "concepto");
  const c = await concepto(cod);
  if (!c || c.importe_libre) throw new Invalida("Este concepto no lleva precio fijo.", "precio");
  const cent = parsearMonto(crudo(f, "precio"));
  if (cent === null || cent <= 0) throw new Invalida("Precio: escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 90, 90,50 o 1.234,00).", "precio");
  const rige = desde(f, "desde");
  const reparto = leerReparto(f);
  if (reparto.length) exigirReparto(reparto, cent);
  if (c.precio_estable && !marca(f, "confirmo") && (await tarifas(cod)).length) {
    throw new Invalida("Este concepto es de precio estable: marca la casilla para confirmar que quieres cambiar su precio.", "confirmo");
  }
  await conCampo("precio", () => rpc("guardar_tarifa", {
    p_concepto: cod, p_vigente_desde: rige, p_precio: cent / 100, p_confirmar: marca(f, "confirmo"), p_fondos: reparto.length ? reparto : null,
  }));
  return { ok: rige > hoyIso() ? "Precio programado." : "Precio guardado." };
});

export const guardarCuenta = accion(async (f, rpc) => {
  const cod = codigo(f, "concepto");
  const c = await concepto(cod);
  if (!c) throw new Invalida("El concepto no existe.", "cuenta");
  if (!crudo(f, "cuenta")) throw new Invalida("Elige la cuenta contable de la lista.", "cuenta");
  const cta = cuenta(f, "cuenta");
  const modo = crudo(f, "fondo");
  const reparto = modo === "reparto" ? leerReparto(f) : [];
  const rige = desde(f, "desde");
  // El reparto suma el precio que rige en la fecha elegida (puede ser uno programado), no el de hoy.
  if (modo === "reparto") exigirReparto(reparto, c.importe_libre ? null : precioEn(await tarifas(cod), rige));
  await conCampo("cuenta", () => rpc("guardar_regla_simple", {
    p_concepto: cod, p_cuenta: cta, p_con_persona: marca(f, "persona"), p_con_fondo: modo === "operacion",
    p_fondos: modo === "reparto" ? reparto : null, p_vigente_desde: rige, p_confirmar: marca(f, "confirmo"),
  }));
  return { ok: "Cuenta guardada." };
});

export const guardarDistribucion = accionCon(async (f, rpc) => {
  const cods = f.getAll("conceptos").filter((x): x is string => typeof x === "string");
  if (cods.length === 0) throw new Invalida("Marca al menos un concepto.", "conceptos");
  const modo = crudo(f, "modo");
  const fondo = modo === "fondo" ? crudo(f, "fondo") : null;
  if (fondo === "") throw new Invalida("Elige el fondo.", "fondo");
  const reparto = modo === "reparto" ? leerReparto(f) : null;
  if (reparto) exigirReparto(reparto, null);
  if (!fondo && !reparto && modo !== "ninguno") throw new Invalida("Elige a dónde van.", "conceptos");
  const rige = desde(f, "desde");
  try {
    await rpc("guardar_distribucion", { p_conceptos: cods, p_fondo: fondo, p_fondos: reparto, p_vigente_desde: rige, p_confirmar: marca(f, "confirmo") });
  } catch (e) {
    if (e instanceof Invalida && /ya tiene un cambio programado/.test(e.message)) throw new Invalida(e.message, "confirmo");
    throw e;
  }
  return { ok: `${cods.length === 1 ? "1 concepto cambiado" : `${cods.length} conceptos cambiados`}${rige > hoyIso() ? `: rige desde el ${formatearFecha(rige)}` : ""}.` };
});

export const guardarUso = accion(async (f, rpc) => {
  const cod = codigo(f, "concepto");
  const uso = crudo(f, "uso"), actual = crudo(f, "actual");
  if (uso && !Object.hasOwn(USOS, uso)) throw new Invalida("Elige un uso de la lista.", "uso");
  if (!uso && !actual) throw new Invalida("Elige un uso.", "uso");
  if (uso) {
    const c = await concepto(cod);
    if (!c || !USOS[uso].aplica(c)) throw new Invalida(`El uso «${USOS[uso].etiqueta}» pide ${USOS[uso].requisito}.`, "uso");
    await conCampo("uso", () => rpc("fijar_uso_concepto", { p_uso: uso, p_concepto: cod }));
    return { ok: `Ahora es el concepto de «${USOS[uso].etiqueta}».` };
  }
  await rpc("fijar_uso_concepto", { p_uso: actual, p_concepto: null });
  return { ok: "Uso quitado." };
});

export const guardarRequisito = accion(async (f, rpc) => {
  const cod = codigo(f, "concepto");
  const r = crudo(f, "requisito");
  if (r && !Object.hasOwn(REQUISITOS, r)) throw new Invalida("Elige un requisito de la lista.", "requisito");
  await rpc("fijar_requisito_concepto", { p_concepto: cod, p_requisito: r || null });
  return { ok: r ? `Ahora cuenta como «${REQUISITOS[r as Requisito]}» para el Canastón.` : "Ya no cuenta para el Canastón." };
});

// «Otro…» de Otros ingresos y Egresos: concepto y regla en una sola transacción (la base llama a las funciones de esta pantalla).
export const crearConceptoRapido = accion(async (f, rpc) => {
  const cta = crudo(f, "cuenta");
  if (!cta) throw new Invalida("Elige la cuenta de la lista.", "cuenta");
  const monto = montoFijo(f);
  const valor = await rpc("crear_concepto_rapido", {
    p_naturaleza: crudo(f, "naturaleza"), p_nombre: texto(f, "nombre", "Nombre", 80, true), p_cuenta: cta, p_fondo: crudo(f, "fondo"),
    ...(monto !== null && { p_precio: monto }),
  }) as string;
  return { ok: "Concepto creado.", valor };
});
