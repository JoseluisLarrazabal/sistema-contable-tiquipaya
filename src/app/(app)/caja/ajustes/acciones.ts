"use server";

import { crearCliente } from "@/lib/supabase/server";
import { fallaDeRpc, type MotivoFalla } from "@/lib/envio-servidor";
import { obtenerContexto } from "@/lib/sesion";

export type RespuestaAjuste = { ok: true; id: string } | { ok: false; motivo: MotivoFalla | "entrada" | "permiso"; mensaje?: string };

export async function registrarAjuste(
  caja: string,
  fecha: string,
  sentido: string,
  importe: string,
  motivo: string,
): Promise<RespuestaAjuste> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM")) {
    return { ok: false, motivo: "permiso", mensaje: "Solo la contadora puede autorizar ajustes de caja." };
  }
  if (!caja || !fecha || !sentido || !importe || !motivo) {
    return { ok: false, motivo: "entrada", mensaje: "Completa todos los campos." };
  }
  const num = Number(importe.replace(",", "."));
  if (!Number.isFinite(num) || num <= 0) {
    return { ok: false, motivo: "entrada", mensaje: "El importe debe ser mayor que cero." };
  }
  const { data, error } = await (await crearCliente()).rpc("registrar_ajuste_caja", {
    p_caja: caja,
    p_fecha: fecha,
    p_sentido: sentido,
    p_importe: num,
    p_motivo: motivo,
  });
  if (error) return fallaDeRpc("registrar_ajuste_caja", error);
  return { ok: true, id: data as string };
}
