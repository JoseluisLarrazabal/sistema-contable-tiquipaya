"use server";

import { crearAccion } from "@/lib/accion";
import { entero, fecha, Invalida, texto, uuid } from "@/lib/socios-entrada";
import { parsearMonto } from "@/lib/dinero";
import { fechaReal } from "@/lib/fechas";
import { novedades } from "@/lib/planilla";

const accion = crearAccion("planillas", "/contabilidad", "CON", "ADM");

export const abrirPlanilla = accion(async (f, rpc) => {
  const [clase, mes = ""] = String(f.get("mes") ?? "").split("|");
  if (!fechaReal(mes)) throw new Invalida("Elige el mes.", "mes");
  return { ok: "Planilla abierta.", ir: `/contabilidad/planillas/${await rpc("abrir_planilla", { p_mes: mes, p_clase: clase })}` };
});

export const guardarLinea = accion(async (f, rpc) => {
  const lista = (k: string) => f.getAll(k).map((v) => String(v).trim());
  const importes = lista("importe"), deudas = lista("deuda");
  const n = novedades(lista("concepto").map((concepto, i) => ({ concepto, escrito: importes[i] ?? "", importe: parsearMonto(importes[i] ?? ""), deuda: deudas[i] ?? "" })));
  if (!n.ok) throw new Invalida(n.error, "novedades");
  await rpc("guardar_planilla_linea", { p_planilla: uuid(f, "planilla"), p_trabajador: uuid(f, "trabajador"), p_dias: String(f.get("dias") ?? "").trim() ? entero(f, "dias", "Días trabajados", 0, 30) : null, p_novedades: n.lista });
  return { ok: `${texto(f, "nombre", "Nombre", 200) ?? "Trabajador"}: guardado.` };
});

// El promedio escrito a mano va siempre con su origen; vacío, lo calcula la base.
function promedioEscrito(f: FormData, campoMotivo: string) {
  const escrito = String(f.get("promedio") ?? "").trim(), centavos = escrito ? parsearMonto(escrito) : null;
  if (escrito && !centavos) throw new Invalida("Escribe un importe mayor que cero, con hasta 2 decimales, o déjalo vacío.", "promedio");
  const motivo = texto(f, campoMotivo, "De dónde sale", 200);
  if (centavos && !motivo) throw new Invalida("Escribe de dónde sale ese promedio.", campoMotivo);
  return { promedio: centavos ? centavos / 100 : null, motivo };
}

export const guardarAguinaldo = accion(async (f, rpc) => {
  const { promedio, motivo } = promedioEscrito(f, "motivo");
  await rpc("guardar_aguinaldo_linea", { p_planilla: uuid(f, "planilla"), p_trabajador: uuid(f, "trabajador"),
    p_dias: String(f.get("dias") ?? "").trim() ? entero(f, "dias", "Días del año", 0, 360) : null, p_promedio: promedio, p_motivo: motivo });
  return { ok: `${texto(f, "nombre", "Nombre", 200) ?? "Trabajador"}: guardado.` };
});

// El total que la persona vio: si el cálculo cambió, la base no aprueba y pide recargar.
export const aprobarPlanilla = accion(async (f, rpc) => {
  const total = Number(f.get("total") || NaN);
  if (!(total >= 0)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  const r = (await rpc("aprobar_planilla", { p_id: uuid(f, "id"), p_total: total })) as { numero: number; fecha: string };
  return { ok: `Planilla aprobada: asiento ${r.numero}/${r.fecha.slice(0, 4)}. Lo de cada persona quedó por pagar en Cuentas.` };
});

export const anularPlanilla = accion(async (f, rpc) => {
  await rpc("anular_planilla", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Planilla anulada. Se puede volver a abrir." };
});

export const abrirFiniquito = accion(async (f, rpc) => ({
  ok: "Finiquito abierto.", ir: `/contabilidad/planillas/finiquito/${await rpc("abrir_finiquito", { p_trabajador: uuid(f, "trabajador", "Elige el trabajador.") })}`,
}));

function importes(f: FormData, campo: "otros" | "descuentos") {
  const lista = (k: string) => f.getAll(`${campo}_${k}`).map((v) => String(v).trim());
  const escritos = lista("importe"), deudas = lista("deuda");
  const n = novedades(lista("nombre").map((concepto, i) => ({ concepto, escrito: escritos[i] ?? "", importe: parsearMonto(escritos[i] ?? ""), deuda: deudas[i] ?? "" })), "escribe el detalle");
  if (!n.ok) throw new Invalida(n.error, campo);
  return n.lista.map(({ concepto, ...x }) => ({ nombre: concepto, ...x }));
}

export const guardarFiniquito = accion(async (f, rpc) => {
  const forzoso = String(f.get("forzoso") ?? "");
  if (!["si", "no"].includes(forzoso)) throw new Invalida("Indica si el retiro fue forzoso.", "forzoso");
  const vacacion = String(f.get("vacacion") ?? "").trim().replace(",", ".");
  if (vacacion && !/^\d{1,3}(\.\d)?$/.test(vacacion)) throw new Invalida("Escribe los días de vacación: 15 o 7,5.", "vacacion");
  const { promedio, motivo } = promedioEscrito(f, "promedio_motivo");
  await rpc("guardar_finiquito", { p_id: uuid(f, "id"), p_datos: {
    motivo: texto(f, "motivo", "Motivo del retiro", 100, true), forzoso: forzoso === "si", vacacion_dias: vacacion ? Number(vacacion) : null, promedio, promedio_motivo: promedio && motivo,
    estado_civil: texto(f, "estado_civil", "Estado civil", 30), edad: String(f.get("edad") ?? "").trim() ? entero(f, "edad", "Edad", 14, 100) : null,
    domicilio: texto(f, "domicilio", "Domicilio", 200), forma_pago: texto(f, "forma_pago", "Forma de pago", 100), otros: importes(f, "otros"), descuentos: importes(f, "descuentos"),
  } });
  return { ok: "Guardado. Revisa los importes antes de aprobar." };
});

export const aprobarFiniquito = accion(async (f, rpc) => {
  const total = Number(f.get("total") || NaN), dia = fecha(f, "fecha");
  if (!(total >= 0)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  if (!dia) throw new Invalida("Elige la fecha del asiento.", "fecha");
  const r = (await rpc("aprobar_finiquito", { p_id: uuid(f, "id"), p_total: total, p_fecha: dia })) as { numero: number; fecha: string };
  return { ok: `Finiquito aprobado: asiento ${r.numero}/${r.fecha.slice(0, 4)}.` };
});

export const anularFiniquito = accion(async (f, rpc) => {
  await rpc("anular_finiquito", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo_anular", "Motivo", 200, true) });
  return { ok: "Finiquito anulado. Se puede volver a hacer." };
});
