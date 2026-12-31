"use server";

import { crearCliente } from "@/lib/supabase/server";
import { ARQUEO } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { mensajeDeError, MENSAJE_GENERICO } from "@/lib/errores";
import { UUID } from "@/lib/socios-entrada";
import { MAX_CANTIDAD, SIN_CANTIDADES } from "@/lib/arqueo";
import { fechaReal } from "@/lib/fechas";

export type UsuarioMov = { usuario: string; entradas: number | string; salidas: number | string; neto: number | string; operaciones: number; anulaciones: number };
export type Conteo = {
  conteo_id: string; caja_id: string; caja_codigo: string; caja_nombre: string; moneda: "BOB" | "USD"; org_nombre: string; fecha: string; hora: string; usuario: string | null;
  cortes: { corte: number; cantidad: number }[]; contado: number | string; esperado: number | string; diferencia: number | string; saldo_inicial: number | string;
  // Dólares contados en una caja en bolivianos: solo informativos, sin conversión.
  cortes_usd: { corte: number; cantidad: number }[]; contado_usd: number | string;
  responsable_nombre: string | null; supervisor_nombre: string | null; // los que se imprimen en las firmas
  usuarios: UsuarioMov[]; // lo del día contado
  anteriores?: { entradas: number | string; salidas: number | string } | null; // lo de días anteriores sin cerrar (falta si la base aún no tiene la migración)
  del_delegado: boolean; estado: "cerrado" | "pendiente" | "recontado";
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
export async function guardarConteo(clave: string, caja: string, cortes: Record<string, number>, motivo: string, cortesUsd: Record<string, number>, dia: string): Promise<Respuesta> {
  await exigirRol("CON", "ADM", "AUX", "SEC"); // qué caja puede contar cada quien lo decide la base
  const buenos = (o: unknown) => typeof o === "object" && o !== null && Object.entries(o).every(([k, v]) => /^\d{1,4}(\.\d{1,2})?$/.test(k) && Number.isInteger(v) && v >= 0 && v <= MAX_CANTIDAD);
  if (!UUID.test(clave) || !UUID.test(caja) || !buenos(cortes) || !buenos(cortesUsd) || typeof motivo !== "string" || !fechaReal(dia)) return { ok: false, error: MENSAJE_GENERICO };
  // Sin ninguna cantidad escrita no se contó nada; los ceros escritos valen y no se guardan.
  if (Object.keys(cortes).length + Object.keys(cortesUsd).length === 0) return { ok: false, error: SIN_CANTIDADES };
  const conBilletes = (o: Record<string, number>) => Object.fromEntries(Object.entries(o).filter(([, v]) => v > 0));
  const { data, error } = await (await crearCliente()).rpc("registrar_conteo", { p_clave: clave, p_caja: caja, p_cortes: conBilletes(cortes), p_motivo: motivo.trim() === "" ? null : motivo, p_cortes_usd: conBilletes(cortesUsd), p_dia: dia });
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

// Varios a la vez: los arqueos del día, desde «Cierre del día». Cada uno pasa por arqueo_detalle, que decide si el rol lo ve.
export async function detallesConteos(conteos: string[]): Promise<{ ok: true; conteos: Conteo[] } | { ok: false; error: string }> {
  await exigirRol(...ARQUEO);
  if (!Array.isArray(conteos) || conteos.length < 1 || conteos.length > 30 || !conteos.every((c) => UUID.test(c))) return { ok: false, error: MENSAJE_GENERICO };
  const supabase = await crearCliente();
  const r = await Promise.all(conteos.map((p_conteo) => supabase.rpc("arqueo_detalle", { p_conteo })));
  const mal = r.find((x) => x.error)?.error;
  if (mal) {
    const m = mensajeDeError(mal);
    if (!m.esperado) console.error(`arqueo: ${mal.code} ${mal.message}`);
    return { ok: false, error: m.mensaje };
  }
  return { ok: true, conteos: r.map((x) => x.data as Conteo) };
}
