"use server";

import { crearCliente } from "@/lib/supabase/server";
import { fallaDeRpc, esSesion, type MotivoFalla } from "@/lib/envio-servidor";
import { validarTraspaso, type EntradaTraspaso } from "@/lib/tesoreria-entrada";
import { UUID } from "@/lib/socios-entrada";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { cajasDeTraspaso, leerTodo, type CajaSaldo, type Fila, type Tasa } from "./datos";

export type Traspaso = { operacion_id: string; serie: string; numero: number; total: number; importe_destino: number; tc: number | null; tc_real: number | null; anulado: boolean };
// confirmar: la tasa real se aleja más de 5 % de la contable; no se registró nada y la pantalla pide confirmar.
export type RespuestaTraspaso =
  | { ok: true; traspaso: Traspaso }
  | { ok: false; motivo: "confirmar"; tc: number; tc_real: number; desvio: number }
  | { ok: false; motivo: MotivoFalla; mensaje?: string; campo?: string };

export async function registrarTraspaso(clave: string, entrada: EntradaTraspaso, confirmar: boolean): Promise<RespuestaTraspaso> {
  if (!UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const supabase = await crearCliente();
  // La validación necesita saber qué cajas hay (moneda y tipo): se leen aquí, no se confía en lo que mande el navegador.
  const c = await cajasDeTraspaso(supabase);
  if ("mensaje" in c) return esSesion(c.codigo ?? "") ? { ok: false, motivo: "sesion" } : { ok: false, motivo: "servicio" };
  const v = validarTraspaso(entrada, c.cajas);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await supabase.rpc("registrar_traspaso", { p_clave: clave, p_datos: v.datos, p_confirmar: confirmar === true });
  if (error) return fallaDeRpc("registrar_traspaso", error);
  const r = data as { requiere_confirmar: boolean; tc: number; tc_real: number; desvio: number } & Partial<Traspaso>;
  if (r.requiere_confirmar) return { ok: false, motivo: "confirmar", tc: r.tc, tc_real: r.tc_real, desvio: r.desvio };
  return { ok: true, traspaso: r as Traspaso };
}

// «¿Quedó registrado el traspaso con esta clave?»: el servidor espera si el envío sigue en curso. null = no se registró.
export type RespuestaConsulta = { ok: true; traspaso: Pick<Traspaso, "operacion_id" | "serie" | "numero" | "total" | "anulado"> | null } | { ok: false; motivo: "sesion" | "servicio" };

export async function consultarTraspaso(clave: string): Promise<RespuestaConsulta> {
  if (!UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("traspaso_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`traspaso_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, traspaso: data ? (data as Traspaso) : null };
}

export type RespuestaLectura = { ok: true; cajas: CajaSaldo[]; lista: Fila[]; tasa: Tasa } | { ok: false; motivo: "sesion" | "servicio" };

// Relee saldos, lista y tasa sin recargar la página: si falla, el componente (y la clave de un envío pendiente) sigue en pantalla.
export async function leerTraspasos(): Promise<RespuestaLectura> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || !LECTURA.includes(ctx.rol)) return { ok: false, motivo: "sesion" };
  const r = await leerTodo(await crearCliente());
  if (r.ok) return r;
  console.error(`leerTraspasos: ${r.codigo ?? ""} ${r.mensaje}`);
  return { ok: false, motivo: esSesion(r.codigo ?? "") ? "sesion" : "servicio" };
}
