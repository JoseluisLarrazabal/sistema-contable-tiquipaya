import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";
import type { Cerrada, Estado } from "@/lib/conciliacion-banco";

async function leer<T>(rpc: string, args: Record<string, unknown>): Promise<{ datos: T } | { error: string; code?: string }> {
  const r = await (await crearCliente()).rpc(rpc, args);
  if (!r.error) return { datos: r.data as T };
  const m = mensajeDeError(r.error);
  if (!m.esperado) console.error(`${rpc}: ${r.error.code ?? ""} ${r.error.message}`);
  return { code: r.error.code, error: m.esperado ? m.mensaje : "No se pudo leer la conciliación. Vuelve a intentarlo." };
}

export const leerConciliacionBanco = (caja: string, corte: string | null) => leer<Estado>("conciliacion_banco", { p_caja_id: caja, p_corte: corte });
export const leerCerrada = (id: string) => leer<Cerrada>("conciliacion_banco_cerrada", { p_cierre: id });
