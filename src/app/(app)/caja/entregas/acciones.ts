"use server";

import { crearCliente } from "@/lib/supabase/server";
import { fallaDeRpc, type MotivoFalla } from "@/lib/envio-servidor";
import { obtenerContexto } from "@/lib/sesion";

export type RespuestaEntrega = { ok: true; id: string } | { ok: false; motivo: MotivoFalla | "entrada" | "permiso"; mensaje?: string };

export async function registrarEntrega(
  responsable: string,
  receptor: string,
  fecha: string,
  importe: string,
  constancia: string,
): Promise<RespuestaEntrega> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok" || (ctx.rol !== "CON" && ctx.rol !== "ADM")) {
    return { ok: false, motivo: "permiso", mensaje: "Solo la contadora puede registrar la entrega de efectivo." };
  }
  if (!responsable || !receptor || !fecha || !importe || !constancia) {
    return { ok: false, motivo: "entrada", mensaje: "Completa todos los campos." };
  }
  const num = Number(importe.replace(",", "."));
  if (!Number.isFinite(num) || num <= 0) {
    return { ok: false, motivo: "entrada", mensaje: "El importe debe ser mayor que cero." };
  }
  const { data, error } = await (await crearCliente()).rpc("registrar_entrega_efectivo", {
    p_responsable: responsable,
    p_receptor: receptor,
    p_fecha: fecha,
    p_importe: num,
    p_constancia: constancia,
  });
  if (error) return fallaDeRpc("registrar_entrega_efectivo", error);
  return { ok: true, id: data as string };
}
