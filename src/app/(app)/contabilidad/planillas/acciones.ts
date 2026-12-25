"use server";

import { crearAccion } from "@/lib/accion";
import { entero, Invalida, texto, uuid } from "@/lib/socios-entrada";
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
  await rpc("guardar_planilla_linea", { p_planilla: uuid(f, "planilla"), p_trabajador: uuid(f, "trabajador"), p_dias: entero(f, "dias", "Días trabajados", 0, 30), p_novedades: n.lista });
  return { ok: `${texto(f, "nombre", "Nombre", 200) ?? "Trabajador"}: guardado.` };
});

// Vacíos, los días y el promedio los calcula la base.
export const guardarAguinaldo = accion(async (f, rpc) => {
  const escrito = String(f.get("promedio") ?? "").trim(), promedio = escrito ? parsearMonto(escrito) : null;
  if (escrito && !promedio) throw new Invalida("Escribe un importe mayor que cero, con hasta 2 decimales, o déjalo vacío.", "promedio");
  const motivo = texto(f, "motivo", "De dónde sale", 200);
  if (promedio && !motivo) throw new Invalida("Escribe de dónde sale ese promedio.", "motivo");
  await rpc("guardar_aguinaldo_linea", { p_planilla: uuid(f, "planilla"), p_trabajador: uuid(f, "trabajador"),
    p_dias: String(f.get("dias") ?? "").trim() ? entero(f, "dias", "Días del año", 0, 360) : null, p_promedio: promedio && promedio / 100, p_motivo: motivo });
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
