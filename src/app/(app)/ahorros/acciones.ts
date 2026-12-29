"use server";

import { revalidatePath } from "next/cache";
import { crearCliente } from "@/lib/supabase/server";
import { obtenerContexto } from "@/lib/sesion";
import { esSesion } from "@/lib/envio-servidor";
import type { Papel } from "@/lib/contingencia";
import { fechaReal } from "@/lib/fechas";
import { UUID } from "@/lib/socios-entrada";
import { validarAhorro, type EntradaAhorro } from "@/lib/tesoreria-entrada";
import type { RespuestaConsulta, RespuestaDoc } from "../cuentas/acciones";
import { enviar, recibo, type DeLaBase, type Recibo } from "./enviar";

export type { Recibo };

export async function registrarAhorro(clave: string, entrada: EntradaAhorro, papel?: Papel | null): Promise<RespuestaDoc<Recibo>> {
  const v = validarAhorro(entrada);
  return v.ok ? enviar("registrar_ahorro", clave, v.datos, papel) : { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
}

// «¿Quedó registrado con esta clave?» (depósito o devolución): el servidor espera si el envío sigue en curso. null = no se registró.
export async function consultarAhorro(clave: string): Promise<RespuestaConsulta<Recibo>> {
  if (!UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("ahorro_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c)) return { ok: false, motivo: "sesion" };
    console.error(`ahorro_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  if (data) revalidatePath("/ahorros", "layout");
  return { ok: true, doc: data ? recibo(data as DeLaBase) : null };
}

// A nombre de quién queda algo que se registra con otra fecha (talonario, corrección): el titular de ese día o, si no tenía, el de ahora.
export type Titular = { persona_id: string; nombre: string; codigo: string; del_dia: boolean };
export async function titularDelVehiculo(vehiculo: string, fecha: string): Promise<{ ok: true; titular: Titular | null } | { ok: false }> {
  if (!UUID.test(vehiculo) || !fechaReal(fecha)) return { ok: false };
  const { data, error } = await (await crearCliente()).rpc("ahorro_titular", { p_vehiculo: vehiculo, p_fecha: fecha });
  if (error) console.error(`ahorro_titular: ${error.code ?? ""} ${error.message}`);
  return error ? { ok: false } : { ok: true, titular: (data as Titular[])[0] ?? null };
}

// Un saldo por persona, vehículo y moneda, y los movimientos.
export type Saldo = { persona_id: string; persona: string; persona_codigo: string | null; vehiculo_id: string | null; placa: string | null; movil: string | null; linea: string | null; anterior: boolean; baja: boolean; moneda: "BOB" | "USD"; saldo: number | string };
export type Movimiento = { operacion_id: string; fecha: string; serie: string; numero: number; moneda: "BOB" | "USD"; importe: number | string; anulado: boolean; fuera_plazo: string | null; vehiculo_id: string | null; placa: string | null; persona: string };

// Lo de una persona y, si se eligió un vehículo, lo de otros titulares en él y los movimientos de ese vehículo. Qué rol puede leerlo lo decide la base.
export async function ahorroDeSocio(persona: string, vehiculo: string | null): Promise<{ ok: true; saldos: Saldo[]; movimientos: Movimiento[] } | { ok: false }> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || !UUID.test(persona) || (vehiculo !== null && !UUID.test(vehiculo))) return { ok: false };
  const supabase = await crearCliente();
  const [suyos, delVehiculo, movimientos] = await Promise.all([
    supabase.rpc("ahorro_por_vehiculo", { p_persona: persona }),
    vehiculo ? supabase.rpc("ahorro_por_vehiculo", { p_vehiculo: vehiculo }) : null,
    supabase.rpc("ahorro_movimientos", vehiculo ? { p_vehiculo: vehiculo } : { p_persona: persona }),
  ]);
  if (suyos.error || delVehiculo?.error || movimientos.error) return { ok: false };
  const otros = ((delVehiculo?.data ?? []) as Saldo[]).filter((x) => x.persona_id !== persona);
  return { ok: true, saldos: [...(suyos.data as Saldo[]), ...otros], movimientos: movimientos.data as Movimiento[] };
}
