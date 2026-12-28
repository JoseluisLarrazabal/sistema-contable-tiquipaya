"use server";

import { crearCliente } from "@/lib/supabase/server";
import { esSesion } from "@/lib/envio-servidor";
import { obtenerContexto } from "@/lib/sesion";

export type Fila = { articulo: string; nombre: string; fecha: string; beneficiario: string | null; cantidad: number; valor: number };

export async function leerVentasPeriodo(desde: string, hasta: string): Promise<{ ok: true; lista: Fila[] } | { ok: false; motivo: "sesion" | "servicio" }> {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return { ok: false, motivo: "sesion" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("materiales_ventas_por_periodo", { p_desde: desde, p_hasta: hasta });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`materiales_ventas_por_periodo: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, lista: ((data ?? []) as { articulo: string; nombre: string; fecha: string; beneficiario: string | null; cantidad: number | string; valor: number | string }[]).map((r) => ({ articulo: r.articulo, nombre: r.nombre, fecha: r.fecha, beneficiario: r.beneficiario, cantidad: Number(r.cantidad), valor: Number(r.valor) })) };
}