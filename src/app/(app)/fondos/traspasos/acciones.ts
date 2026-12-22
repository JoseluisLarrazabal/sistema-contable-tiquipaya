"use server";

import { crearCliente } from "@/lib/supabase/server";
import { fallaDeRpc, type MotivoFalla } from "@/lib/envio-servidor";
import { obtenerContexto } from "@/lib/sesion";

export type RespuestaTraspaso = { ok: true; id: string } | { ok: false; motivo: MotivoFalla | "entrada" | "permiso"; mensaje?: string };

export async function registrarTraspaso(
  origen: string,
  destino: string,
  fecha: string,
  importe: string,
  motivo: string,
): Promise<RespuestaTraspaso> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM")) {
    return { ok: false, motivo: "permiso", mensaje: "Solo la contadora puede registrar traspasos entre fondos." };
  }
  if (!origen || !destino || !fecha || !importe || !motivo) {
    return { ok: false, motivo: "entrada", mensaje: "Completa todos los campos." };
  }
  const num = Number(importe.replace(",", "."));
  if (!Number.isFinite(num) || num <= 0) {
    return { ok: false, motivo: "entrada", mensaje: "El importe debe ser mayor que cero." };
  }
  const { data, error } = await (await crearCliente()).rpc("registrar_traspaso_fondo", {
    p_fondo_origen: origen,
    p_fondo_destino: destino,
    p_fecha: fecha,
    p_importe: num,
    p_motivo: motivo,
  });
  if (error) return fallaDeRpc("registrar_traspaso_fondo", error);
  return { ok: true, id: data as string };
}
