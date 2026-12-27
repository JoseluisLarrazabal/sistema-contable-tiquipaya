"use server";

import { crearAccion } from "@/lib/accion";
import { cuenta, Invalida } from "@/lib/configuracion-entrada";
import { fechaReal } from "@/lib/fechas";

const accion = crearAccion("planillas", "/configuracion", "CON", "ADM");

export const guardarCuentaPlanilla = accion(async (f, rpc) => {
  if (!String(f.get("cuenta") ?? "").trim()) throw new Invalida("Elige la cuenta de la lista.", "cuenta");
  await rpc("guardar_planilla_cuenta", { p_rubro: String(f.get("rubro") ?? ""), p_cuenta: cuenta(f, "cuenta"), p_fondo: String(f.get("fondo") ?? "") || null });
  return { ok: "Cuenta guardada." };
});

export const guardarEncabezado = accion(async (f, rpc) => {
  await rpc("guardar_boleta_encabezado", { p_lineas: String(f.get("encabezado") ?? "").split(/\r?\n/).filter((l) => l.trim()) });
  return { ok: "Encabezado guardado." };
});

export const guardarConcepto = accion(async (f, rpc) => {
  const k = (n: string) => String(f.get(n) ?? "").trim();
  if (!k("codigo")) throw new Invalida("Escribe un código corto, por ejemplo BONO.", "codigo");
  if (!k("nombre")) throw new Invalida("Escribe el nombre.", "nombre");
  await rpc("guardar_planilla_concepto", { p_codigo: k("codigo"), p_nombre: k("nombre"), p_clase: k("clase"), p_modo: k("modo"), p_activo: f.get("activo") !== "no", p_nuevo: f.get("nuevo") === "si" });
  return { ok: "Concepto guardado." };
});

export const guardarParametro = accion(async (f, rpc) => {
  const desde = String(f.get("desde") ?? "").trim(), valor = String(f.get("valor") ?? "").trim().replace(",", ".");
  if (!fechaReal(desde)) throw new Invalida("Elige desde qué fecha rige.", "desde");
  if (/^\d{1,3}(\.\d{3})+$/.test(String(f.get("valor") ?? "").trim())) throw new Invalida("Escribe el número sin punto de miles, por ejemplo 2750.", "valor"); // «2.750» se leería 2,75
  if (!/^\d{1,7}(\.\d{1,6})?$/.test(valor)) throw new Invalida("Escribe un número, por ejemplo 90 o 12,5.", "valor");
  await rpc("guardar_parametro_laboral", { p_codigo: String(f.get("codigo") ?? ""), p_desde: desde, p_valor: Number(valor) });
  return { ok: "Parámetro guardado." };
});
