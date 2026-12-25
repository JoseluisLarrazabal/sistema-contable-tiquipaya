"use server";

import { crearAccion } from "@/lib/accion";
import { cuenta, Invalida, texto } from "@/lib/configuracion-entrada";

const accion = crearAccion("planillas", "/configuracion", "CON", "ADM");

export const guardarCuentaPlanilla = accion(async (f, rpc) => {
  if (!String(f.get("cuenta") ?? "").trim()) throw new Invalida("Elige la cuenta de la lista.", "cuenta");
  await rpc("guardar_planilla_cuenta", { p_rubro: String(f.get("rubro") ?? ""), p_cuenta: cuenta(f, "cuenta"), p_fondo: String(f.get("fondo") ?? "") || null });
  return { ok: "Cuenta guardada." };
});

export const guardarEncabezado = accion(async (f, rpc) => {
  await rpc("guardar_boleta_encabezado", { p_texto: texto(f, "encabezado", "Encabezado", 300) });
  return { ok: "Encabezado guardado." };
});
