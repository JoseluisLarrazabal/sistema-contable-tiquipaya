"use server";

import { crearAccion } from "@/lib/accion";
import { fecha, uuid } from "@/lib/configuracion-entrada";
import { uuidOpcional } from "@/lib/socios-entrada";
import { formatearFecha } from "@/lib/buscar";
import { montoMoneda } from "@/lib/arqueo";
import { aCentavos } from "@/lib/dinero";
import { fechaReal } from "@/lib/fechas";
import { s, validarEgreso } from "@/lib/egresos-entrada";
import { asientoAnio, asientoNumero, categoria, costo, datosCalculo, depInicial, estado, fechaCompra, Invalida, marcado, texto, vidaUtil } from "@/lib/activos-entrada";

// Alta y corrección, mejoras, reclasificación, deterioro y la baja de activos fijos. Solo Contabilidad y Administración escriben; el resto consulta.
const accion = crearAccion("activos", "/contabilidad", "CON", "ADM");

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

// Sin «id» es alta: el código se numera solo en la base. Con «id» corrige el activo que ya existe.
export const guardarActivo = accion(async (f, rpc) => {
  const id = crudo(f, "id") ? uuid(f, "id") : null;
  const compra = fechaCompra(f, "fecha_compra"), total = costo(f, "costo");
  const datos = {
    categoria: categoria(f, "categoria"),
    nombre: texto(f, "nombre", "Nombre", 100, true),
    fecha_compra: compra,
    costo: total,
    ubicacion: texto(f, "ubicacion", "Ubicación", 100, false),
    responsable: texto(f, "responsable", "Responsable", 100, false),
    asiento_numero: asientoNumero(f, "asiento_numero"),
    asiento_anio: asientoAnio(f, "asiento_anio"),
    estado: estado(f, "estado"),
    ...depInicial(f),
    ...datosCalculo(f, compra, total),
  };
  try {
    await rpc("guardar_activo", { p_id: id, p_datos: datos });
  } catch (e) {
    const campo = e instanceof Invalida && (/asiento/i.test(e.message) ? "asiento_numero" : /el motivo del cambio/.test(e.message) ? "motivo" : null);
    throw campo ? new Invalida((e as Invalida).message, campo) : e; // bajo su campo
  }
  return id ? { ok: "Activo guardado." } : { ok: "Activo registrado.", ir: "/contabilidad/activos" };
});

// Alta que paga: en una sola transacción quedan el activo, el egreso con su comprobante y el asiento. La «clave» evita comprar dos veces al reintentar.
export const comprarActivo = accion(async (f, rpc) => {
  const fechaDeCompra = fechaCompra(f, "fecha_compra");
  const nombre = texto(f, "nombre", "Nombre", 100, true), cat = categoria(f, "categoria");
  // Las mismas reglas de un egreso para el dinero; el concepto lo pone la base.
  const pago = validarEgreso({ caja: s(f.get("caja")), concepto: "compra", importe: s(f.get("costo")), fondo: "", persona: s(f.get("persona")),
    beneficiario: s(f.get("beneficiario")), glosa: s(f.get("glosa")), respaldo: s(f.get("respaldo")) });
  if (!pago.ok) throw new Invalida(pago.error, pago.campo === "importe" ? "costo" : pago.campo);
  const { caja, importe, glosa, respaldo, persona_id, beneficiario } = pago.datos;
  // El residual va en Bs y el importe puede estar en dólares: que no pase del costo lo comprueba la base.
  const calculo = datosCalculo(f, fechaDeCompra, Infinity);
  const r = (await rpc("comprar_activo", { p_clave: crudo(f, "clave"), p_aceptar_duplicado: f.get("confirmar") === "si", p_datos: {
    categoria: cat, nombre, fecha_compra: fechaDeCompra, costo: importe, caja, glosa, respaldo, persona_id, beneficiario,
    ubicacion: texto(f, "ubicacion", "Ubicación", 100, false), responsable: texto(f, "responsable", "Responsable", 100, false),
    en_uso_desde: calculo.en_uso_desde, valor_residual: calculo.valor_residual, vida_util_anios: calculo.vida_util_anios,
  } })) as { id: string; comprobante: string; previo?: { comprobante: string; total: number; moneda: string; creado_por_email: string | null } };
  if (r.previo) {
    const { comprobante, total, moneda, creado_por_email: quien } = r.previo;
    return { ok: "", si: "Sí, es otra compra: registrar",
      confirmar: `Hoy ya se registró la compra de un activo a este proveedor: ${comprobante} por ${montoMoneda(aCentavos(total), moneda)}${quien ? `, registrada por ${quien}` : ""}. ¿Es otra compra?` };
  }
  return { ok: `Compra registrada: ${r.comprobante}.`, ir: `/contabilidad/activos/${r.id}` };
});

// No se borra: se da de baja con motivo, y si está en los libros sale su asiento. El motivo queda en la bitácora.
export const darBajaActivo = accion(async (f, rpc) => {
  const id = uuid(f, "id");
  const motivo = texto(f, "motivo", "Motivo de la baja", 200, true)!;
  if (!marcado(f, "confirmo")) throw new Invalida("Marca la casilla para confirmar que das de baja este activo.", "confirmo");
  const dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Fecha de la baja: es obligatoria.", "fecha");
  await rpc("dar_baja_activo", { p_id: id, p_datos: { fecha: dia, motivo, recibo: uuidOpcional(f, "recibo"), sin_asiento: marcado(f, "sin_asiento") } });
  return { ok: "Activo dado de baja." };
});

export const anularBajaActivo = accion(async (f, rpc) => {
  await rpc("anular_baja_activo", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Baja anulada: el activo vuelve a estar en uso." };
});

const motivo = (f: FormData) => texto(f, "motivo", "Motivo", 200, true)!;
const obligatoria = (f: FormData) => {
  const dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Fecha: es obligatoria.", "fecha");
  return dia;
};
// El valor neto que se vio en pantalla: la base rechaza un segundo envío o un dato que otro ya cambió.
const visto = (f: FormData) => {
  const v = Number(crudo(f, "neto") || NaN);
  if (!Number.isFinite(v)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  return v;
};

export const registrarMejora = accion(async (f, rpc) => {
  const numero = asientoNumero(f, "asiento_numero");
  if (!numero) throw new Invalida("Número del asiento: es obligatorio.", "asiento_numero");
  await rpc("registrar_mejora", { p_id: uuid(f, "id"), p_datos: {
    asiento_numero: numero, asiento_anio: asientoAnio(f, "asiento_anio"), importe: costo(f, "importe", "Importe"), vida_util_anios: vidaUtil(f, "vida_util_anios"), motivo: motivo(f), neto: visto(f),
  } });
  return { ok: "Mejora registrada: la depreciación la reparte desde su mes." };
});

export const reclasificarActivo = accion(async (f, rpc) => {
  const disponible = crudo(f, "disponible");
  if (disponible && !fechaReal(disponible)) throw new Invalida("Disponible desde: escribe una fecha válida.", "disponible");
  await rpc("reclasificar_activo", { p_id: uuid(f, "id"), p_datos: { fecha: obligatoria(f), categoria: categoria(f, "categoria"), disponible: disponible || null, motivo: motivo(f) } });
  return { ok: "Activo reclasificado." };
});

export const registrarDeterioro = accion(async (f, rpc) => {
  await rpc("registrar_deterioro", { p_id: uuid(f, "id"), p_datos: { fecha: obligatoria(f), importe: costo(f, "importe", "Importe"), motivo: motivo(f), neto: visto(f) } });
  return { ok: "Deterioro registrado." };
});

export const anularMovimiento = accion(async (f, rpc) => {
  await rpc("anular_movimiento_activo", { p_movimiento: uuid(f, "id"), p_motivo: motivo(f) });
  return { ok: "Anulado." };
});

export const registrarDepreciacion = accion(async (f, rpc) => {
  const hasta = crudo(f, "hasta"), total = Number(crudo(f, "total"));
  if (!fechaReal(hasta) || !(total > 0)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  const r = (await rpc("registrar_depreciacion", { p_hasta: hasta, p_total: total })) as { numero: number };
  return { ok: `Depreciación al ${formatearFecha(hasta)} registrada: asiento ${r.numero}/${hasta.slice(0, 4)}.` };
});

export const anularDepreciacion = accion(async (f, rpc) => {
  await rpc("anular_depreciacion", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Depreciación anulada. Ese mes se puede volver a calcular." };
});
