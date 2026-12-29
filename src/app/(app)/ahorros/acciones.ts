"use server";

import { crearCliente } from "@/lib/supabase/server";
import { esSesion } from "@/lib/envio-servidor";
import { UUID } from "@/lib/socios-entrada";

export type Ahorro = { operacion_id: string; serie: string; numero: number; total: number; moneda: "BOB" | "USD"; anulado: boolean };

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

// Lo ahorrado por el socio, por moneda (nunca sumadas), y sus movimientos.
export type Ahorrado = { moneda: "BOB" | "USD"; saldo: number | string }[];
export type Movimiento = { operacion_id: string; fecha: string; serie: string; numero: number; moneda: "BOB" | "USD"; importe: number | string; anulado: boolean; fuera_plazo: string | null };
