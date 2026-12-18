import { crearCliente } from "@/lib/supabase/server";

// Lecturas por vistas v_* (security_invoker) y la RPC estado_configuracion. Un error de lectura llega a error.tsx.
export type Item = { clave: string; titulo: string; ok: boolean; aviso: boolean; detalle: string; ruta: string };
export type Gestion = { id: string; anio: number; fecha_inicio: string; fecha_fin: string; estado: string };
export type Serie = { codigo: string; nombre: string; ultimo: number; usada: boolean };
export type Caja = { id: string; codigo: string; nombre: string; tipo: string; moneda: string; cuenta_codigo: string };
export type Fondo = { id: string; codigo: string; nombre: string; vigente_desde: string; vigente_hasta: string | null };
export type Linea = { id: string; codigo: string; nombre: string };

function ok<T>(r: { data: T | null; error: { message: string } | null }): T {
  if (r.error) throw new Error(r.error.message);
  return (r.data ?? []) as T;
}

export async function estado(): Promise<Item[]> {
  const sb = await crearCliente();
  return ok(await sb.rpc("estado_configuracion")) as Item[];
}
export async function gestiones(): Promise<Gestion[]> {
  return ok(await (await crearCliente()).from("v_gestiones").select("*").order("anio", { ascending: false }));
}
export async function series(): Promise<Serie[]> {
  return ok(await (await crearCliente()).from("v_series").select("codigo,nombre,ultimo,usada").order("codigo"));
}
export async function cajas(): Promise<Caja[]> {
  return ok(await (await crearCliente()).from("v_cajas_catalogo").select("*").order("codigo"));
}
export async function fondos(): Promise<Fondo[]> {
  return ok(await (await crearCliente()).from("v_centros_costo").select("*").order("codigo"));
}
export async function lineas(): Promise<Linea[]> {
  return ok(await (await crearCliente()).from("v_lineas").select("id,codigo,nombre").order("codigo"));
}
