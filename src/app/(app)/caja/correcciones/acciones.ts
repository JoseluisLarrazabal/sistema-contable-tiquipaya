"use server";

import { crearAccion } from "@/lib/accion";
import { uuid } from "@/lib/socios-entrada";

const accion = crearAccion("correcciones", "/caja/correcciones", "CON", "ADM");

export const vincular = accion(async (f, rpc) => {
  await rpc("vincular_correccion", { p_anulada: uuid(f, "anulada"), p_correcta: uuid(f, "correcta", "Elige el recibo correcto.") });
  return { ok: "Recibo correcto guardado." };
});

export const quitar = accion(async (f, rpc) => {
  await rpc("vincular_correccion", { p_anulada: uuid(f, "anulada"), p_correcta: null });
  return { ok: "Se quitó el vínculo. Los recibos no cambian." };
});
