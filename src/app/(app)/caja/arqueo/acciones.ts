"use server";

import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { mensajeDeError, MENSAJE_GENERICO } from "@/lib/errores";
import { UUID } from "@/lib/socios-entrada";
import { MAX_CANTIDAD } from "@/lib/arqueo";

export type UsuarioMov = { usuario: string; entradas: number | string; salidas: number | string; neto: number | string; operaciones: number; anulaciones: number };
export type Conteo = {
  conteo_id: string; caja_id: string; caja_codigo: string; caja_nombre: string; moneda: "BOB" | "USD"; org_nombre: string; fecha: string; hora: string; usuario: string | null;
  cortes: { corte: number; cantidad: number }[]; contado: number | string; esperado: number | string; diferencia: number | string; saldo_inicial: number | string;
  usuarios: UsuarioMov[]; estado: "cerrado" | "pendiente" | "recontado";
  cierre: { justificacion: string | null; cerrado_por: string | null; fecha: string; hora: string } | null;
};
export type Respuesta = { ok: true; conteo: Conteo } | { ok: false; error: string };

const falla = (e: { code?: string | null; message?: string }): Respuesta => {
  const r = mensajeDeError(e);
  if (!r.esperado) console.error(`arqueo: ${e.code} ${e.message}`);
  return { ok: false, error: r.mensaje };
};

// Las tres acciones se autorizan solas (el proxy no cubre las Server Actions). El esperado y la diferencia los calcula la base.
export async function guardarConteo(clave: string, caja: string, cortes: Record<string, number>): Promise<Respuesta> {
  await exigirRol("CON", "ADM");
  const buenos = typeof cortes === "object" && cortes !== null && Object.entries(cortes).every(([k, v]) => /^\d{1,4}(\.\d{1,2})?$/.test(k) && Number.isInteger(v) && v >= 0 && v <= MAX_CANTIDAD);
  if (!UUID.test(clave) || !UUID.test(caja) || !buenos) return { ok: false, error: MENSAJE_GENERICO };
  const { data, error } = await (await crearCliente()).rpc("registrar_conteo", { p_clave: clave, p_caja: caja, p_cortes: cortes });
  return error ? falla(error) : { ok: true, conteo: data as Conteo };
}

export async function cerrarConteo(conteo: string, justificacion: string): Promise<Respuesta> {
  await exigirRol("CON", "ADM");
  if (!UUID.test(conteo) || typeof justificacion !== "string") return { ok: false, error: MENSAJE_GENERICO };
  const { data, error } = await (await crearCliente()).rpc("cerrar_arqueo", { p_conteo: conteo, p_justificacion: justificacion.trim() === "" ? null : justificacion });
  return error ? falla(error) : { ok: true, conteo: data as Conteo };
}

export async function detalleConteo(conteo: string): Promise<Respuesta> {
  await exigirRol("CON", "ADM");
  if (!UUID.test(conteo)) return { ok: false, error: MENSAJE_GENERICO };
  const { data, error } = await (await crearCliente()).rpc("arqueo_detalle", { p_conteo: conteo });
  return error ? falla(error) : { ok: true, conteo: data as Conteo };
}
