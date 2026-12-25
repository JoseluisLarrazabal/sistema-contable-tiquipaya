"use server";

import { crearCliente } from "@/lib/supabase/server";
import { fallaDeRpc, esSesion, type MotivoFalla } from "@/lib/envio-servidor";
import { validarAhorro, type EntradaAhorro } from "@/lib/tesoreria-entrada";
import { UUID } from "@/lib/socios-entrada";
import { esFechaReal } from "@/lib/cobro-entrada";
import { conPapel, papelValido, type Papel } from "@/lib/contingencia";
import type { Plazos } from "@/lib/plazos";
import { obtenerContexto } from "@/lib/sesion";
import { leerTodo, type Fila, type Tasa } from "./datos";

export type Ahorro = { operacion_id: string; serie: string; numero: number; total: number; moneda: "BOB" | "USD"; anulado: boolean };
export type RespuestaAhorro = { ok: true; ahorro: Ahorro } | { ok: false; motivo: MotivoFalla | "recargar"; mensaje?: string; campo?: string };

export async function registrarAhorro(clave: string, entrada: EntradaAhorro, papel?: Papel | null): Promise<RespuestaAhorro> {
  if (!UUID.test(clave) || !papelValido(papel)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarAhorro(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await (await crearCliente()).rpc(...conPapel("registrar_ahorro", { p_clave: clave, p_datos: v.datos }, papel));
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
    if (esSesion(c)) return { ok: false, motivo: "sesion" };
    console.error(`ahorro_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, ahorro: data ? (data as Ahorro) : null };
}

export type RespuestaLectura = { ok: true; lista: Fila[]; tasa: Tasa; plazos: Plazos } | { ok: false; motivo: "sesion" | "servicio" };

// Relee la lista y la tasa sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function leerAhorros(fecha?: string): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok") return { ok: false, motivo: "sesion" };
  const r = await leerTodo(await crearCliente(), esFechaReal(fecha ?? "") ? fecha : undefined);
  if (r.ok) return r;
  console.error(`leerAhorros: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: esSesion(r.codigo ?? "") ? "sesion" : "servicio" };
}

// Lo ahorrado por el socio, por moneda (nunca sumadas), y sus movimientos. Qué rol puede lo decide la base.
export type Ahorrado = { moneda: "BOB" | "USD"; saldo: number | string }[];
export type Movimiento = { operacion_id: string; fecha: string; serie: string; numero: number; moneda: "BOB" | "USD"; importe: number | string; anulado: boolean; fuera_plazo: string | null };
export async function ahorroDeSocio(persona: string): Promise<{ ok: true; ahorrado: Ahorrado; movimientos: Movimiento[] } | { ok: false }> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || !UUID.test(persona)) return { ok: false };
  const supabase = await crearCliente();
  const [saldo, movimientos] = await Promise.all([
    supabase.rpc("ahorro_de_persona", { p_persona: persona }),
    supabase.rpc("ahorro_movimientos", { p_persona: persona }),
  ]);
  if (saldo.error || movimientos.error) return { ok: false };
  return { ok: true, ahorrado: saldo.data as Ahorrado, movimientos: movimientos.data as Movimiento[] };
}
