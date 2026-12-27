"use server";

import { crearCliente } from "@/lib/supabase/server";
import { buscable, type Fila } from "@/lib/buscar";
import { motivoDeRpc } from "@/lib/envio-servidor";

export type Respuesta = { ok: true; filas: Fila[] } | { ok: false; motivo: "corto" | "sesion" | "permiso" | "servicio" };

// La autorización la hace buscar_socios (exigir_rol con el JWT de las cookies); aquí solo se traduce el error.
export async function buscarSocios(texto: string): Promise<Respuesta> {
  const t = String(texto ?? "").trim().slice(0, 100);
  if (!buscable(t)) return { ok: false, motivo: "corto" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("buscar_socios", { p_texto: t });
  if (error) return { ok: false, motivo: motivoDeRpc(error) };
  return { ok: true, filas: data as Fila[] };
}
