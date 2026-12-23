"use server";

import { crearCliente } from "@/lib/supabase/server";
import { ARQUEO } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { mensajeDeError, MENSAJE_GENERICO } from "@/lib/errores";
import { UUID } from "@/lib/socios-entrada";
import { MAX_CANTIDAD } from "@/lib/arqueo";

export type UsuarioMov = { usuario: string; entradas: number | string; salidas: number | string; neto: number | string; operaciones: number; anulaciones: number };
export type Conteo = {
  conteo_id: string; caja_id: string; caja_codigo: string; caja_nombre: string; moneda: "BOB" | "USD"; org_nombre: string; fecha: string; hora: string; usuario: string | null;
  cortes: { corte: number; cantidad: number }[]; contado: number | string; esperado: number | string; diferencia: number | string; saldo_inicial: number | string;
  usuarios: UsuarioMov[]; del_delegado: boolean; estado: "cerrado" | "pendiente" | "recontado";
  cierre: { justificacion: string | null; cerrado_por: string | null; fecha: string; hora: string } | null;
  dia: string | null; motivo: string | null; // dia: el del precierre en que se contó; motivo: por qué se volvió a contar
  anulaciones: { recibo: string; anulacion: string; importe: number | string; motivo: string | null; usuario: string | null; fecha: string; hora: string }[];
  ajuste: { motivo: string; respaldo: string; preparado_por: string | null; autorizado_por: string | null; recibo: string | null; anulado: boolean | null } | null;
};
// pideMotivo: la base exige el motivo del nuevo conteo (otra pantalla ya contó esta caja).
export type Respuesta = { ok: true; conteo: Conteo } | { ok: false; error: string; pideMotivo?: boolean };

const falla = (e: { code?: string | null; message?: string; hint?: string | null }): Respuesta => {
  const r = mensajeDeError(e);
  if (!r.esperado) console.error(`arqueo: ${e.code} ${e.message}`);
  return { ok: false, error: r.mensaje, pideMotivo: e.hint === "motivo" };
};

// Las tres acciones se autorizan solas (el proxy no cubre las Server Actions). El esperado y la diferencia los calcula la base.
export async function guardarConteo(clave: string, caja: string, cortes: Record<string, number>, motivo: string): Promise<Respuesta> {
  await exigirRol("CON", "ADM", "AUX", "SEC"); // qué caja puede contar cada quien lo decide la base
  const buenos = typeof cortes === "object" && cortes !== null && Object.entries(cortes).every(([k, v]) => /^\d{1,4}(\.\d{1,2})?$/.test(k) && Number.isInteger(v) && v >= 0 && v <= MAX_CANTIDAD);
  if (!UUID.test(clave) || !UUID.test(caja) || !buenos || typeof motivo !== "string") return { ok: false, error: MENSAJE_GENERICO };
  const { data, error } = await (await crearCliente()).rpc("registrar_conteo", { p_clave: clave, p_caja: caja, p_cortes: cortes, p_motivo: motivo.trim() === "" ? null : motivo });
  return error ? falla(error) : { ok: true, conteo: data as Conteo };
}

export async function cerrarConteo(conteo: string, justificacion: string): Promise<Respuesta> {
  await exigirRol("CON", "ADM", "AUX", "SEC");
  if (!UUID.test(conteo) || typeof justificacion !== "string") return { ok: false, error: MENSAJE_GENERICO };
  const { data, error } = await (await crearCliente()).rpc("cerrar_arqueo", { p_conteo: conteo, p_justificacion: justificacion.trim() === "" ? null : justificacion });
  return error ? falla(error) : { ok: true, conteo: data as Conteo };
}

export async function detalleConteo(conteo: string): Promise<Respuesta> {
  await exigirRol(...ARQUEO);
  if (!UUID.test(conteo)) return { ok: false, error: MENSAJE_GENERICO };
  const { data, error } = await (await crearCliente()).rpc("arqueo_detalle", { p_conteo: conteo });
  return error ? falla(error) : { ok: true, conteo: data as Conteo };
}
