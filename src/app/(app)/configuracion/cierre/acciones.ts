"use server";

import { crearAccion } from "@/lib/accion";
import { cuenta, Invalida, texto } from "@/lib/configuracion-entrada";

const accion = crearAccion("configuracion-cierre", "/configuracion/cierre", "CON", "ADM");

export const guardarCuentasCierre = accion(async (f, rpc) => {
  for (const k of ["resultado", "excedente", "deficit"]) if (!String(f.get(k) ?? "").trim()) throw new Invalida("Elige la cuenta de la lista.", k);
  await rpc("guardar_cuentas_cierre", { p_resultado: cuenta(f, "resultado"), p_excedente: cuenta(f, "excedente"), p_deficit: cuenta(f, "deficit") });
  return { ok: "Cuentas guardadas." };
});

export const guardarTipoAjuste = accion(async (f, rpc) => {
  const activo = f.get("activo") === "si";
  await rpc("guardar_ajuste_tipo", { p_tipo: String(f.get("tipo") ?? ""), p_activo: activo, p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: activo ? "Tipo habilitado." : "Tipo apagado. Lo ya registrado no cambia." };
});
