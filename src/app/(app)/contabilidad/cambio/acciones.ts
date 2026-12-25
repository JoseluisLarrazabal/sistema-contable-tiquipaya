"use server";

import { crearAccion } from "@/lib/accion";
import { formatearFecha } from "@/lib/buscar";
import { Invalida, texto, uuid } from "@/lib/configuracion-entrada";
import { fechaReal } from "@/lib/fechas";

const accion = crearAccion("ajuste-cambio", "/contabilidad", "CON", "ADM");

// Los importes que la persona vio: si el cálculo cambió, la base no registra y pide recargar.
export const registrarAjusteCambio = accion(async (f, rpc) => {
  const fecha = String(f.get("fecha") ?? ""), ganancia = Number(f.get("ganancia") || NaN), perdida = Number(f.get("perdida") || NaN);
  if (!fechaReal(fecha) || !(ganancia >= 0) || !(perdida >= 0)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  const r = (await rpc("registrar_ajuste_cambio", { p_fecha: fecha, p_ganancia: ganancia, p_perdida: perdida })) as { numero: number };
  return { ok: `Ajuste al ${formatearFecha(fecha)} registrado: asiento ${r.numero}/${fecha.slice(0, 4)}.` };
});

export const anularAjusteCambio = accion(async (f, rpc) => {
  await rpc("anular_ajuste_cambio", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Ajuste anulado. Esa fecha se puede volver a calcular." };
});
