"use server";

import { crearCliente } from "@/lib/supabase/server";
import { fallaDeRpc, esSesion, type MotivoFalla } from "@/lib/envio-servidor";
import { validarAhorro, type EntradaAhorro } from "@/lib/tesoreria-entrada";
import { UUID } from "@/lib/socios-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { leerTodo, type Fila, type Tasa } from "./datos";

export type Ahorro = { operacion_id: string; serie: string; numero: number; total: number; moneda: "BOB" | "USD"; anulado: boolean };
export type RespuestaAhorro = { ok: true; ahorro: Ahorro } | { ok: false; motivo: MotivoFalla | "recargar"; mensaje?: string; campo?: string };

export async function registrarAhorro(clave: string, entrada: EntradaAhorro): Promise<RespuestaAhorro> {
  if (!UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarAhorro(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await (await crearCliente()).rpc("registrar_ahorro", { p_clave: clave, p_datos: v.datos });
  if (error) return fallaDeRpc("registrar_ahorro", error);
  return { ok: true, ahorro: data as Ahorro };
}

// «¿Quedó registrado el ahorro con esta clave?»: el servidor espera si el envío sigue en curso. null = no se registró.
export type RespuestaConsulta = { ok: true; ahorro: Ahorro | null } | { ok: false; motivo: "sesion" | "servicio" };

export async function consultarAhorro(clave: string): Promise<RespuestaConsulta> {
  if (!UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("ahorro_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`ahorro_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, ahorro: data ? (data as Ahorro) : null };
}

export type RespuestaLectura = { ok: true; lista: Fila[]; tasa: Tasa } | { ok: false; motivo: "sesion" | "servicio" };

// Relee la lista y la tasa sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function leerAhorros(): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM")) return { ok: false, motivo: "sesion" };
  const r = await leerTodo(await crearCliente());
  if (r.ok) return r;
  console.error(`leerAhorros: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: esSesion(r.codigo ?? "") ? "sesion" : "servicio" };
}

// Lo ahorrado por el socio, por moneda (nunca sumadas).
export type Ahorrado = { moneda: "BOB" | "USD"; saldo: number | string }[];
export async function ahorroDeSocio(persona: string): Promise<{ ok: true; ahorrado: Ahorrado } | { ok: false }> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM") || !UUID.test(persona)) return { ok: false };
  const { data, error } = await (await crearCliente()).rpc("ahorro_de_persona", { p_persona: persona });
  if (error) return { ok: false };
  return { ok: true, ahorrado: data as Ahorrado };
}
