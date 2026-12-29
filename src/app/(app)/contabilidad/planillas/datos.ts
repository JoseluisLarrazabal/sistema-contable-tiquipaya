import { redirect } from "next/navigation";
import { propiaPrimero } from "@/lib/caja-propia";
import type { Planilla } from "@/lib/planilla";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";

export function exigirPlanilla(error: { code?: string; message: string } | null) {
  if (!error) return;
  if (error.code === "42501") redirect("/sin-acceso");
  if (error.code?.startsWith("PGRST30")) redirect("/entrar");
  throw new Error(`planillas: ${error.code} ${error.message}`);
}

export async function leerPlanilla(id: string): Promise<Planilla | null> {
  if (!UUID.test(id)) return null;
  const { data, error } = await (await crearCliente()).rpc("planilla_ver", { p_id: id });
  exigirPlanilla(error);
  return data as Planilla | null;
}

export type CajaPago = { codigo: string; nombre: string; banco: boolean; saldo: number };

// De dónde puede salir un sueldo, como en Cuentas y Egresos: las cajas generales y el banco general, en Bs, con su saldo de hoy.
export async function leerCajasPago(): Promise<CajaPago[]> {
  const supabase = await crearCliente();
  const [cajas, bancos] = await Promise.all([supabase.rpc("caja_diaria"), supabase.from("v_cajas_catalogo").select("codigo").eq("tipo", "banco").eq("uso", "general")]);
  exigirPlanilla(cajas.error ?? bancos.error);
  const generales = new Set((bancos.data ?? []).map((b) => b.codigo as string));
  const todas = cajas.data as { codigo: string; nombre: string; tipo: string; moneda: string; saldo_final: number | string }[];
  return propiaPrimero(supabase, todas.filter((c) => c.moneda === "BOB" && (c.tipo === "ingresos" || generales.has(c.codigo)))
    .map((c) => ({ codigo: c.codigo, nombre: c.nombre, banco: c.tipo === "banco", saldo: Number(c.saldo_final) })));
}
