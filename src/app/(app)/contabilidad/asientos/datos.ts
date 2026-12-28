import type { SupabaseClient } from "@supabase/supabase-js";
import type { CuentaOpcion } from "@/lib/asientos-entrada";

export type Opciones = { hoy: string; cuentas: CuentaOpcion[]; fondos: { codigo: string; nombre: string }[] };
export type LineaAsiento = { cuenta: string; nombre: string; debe: number; haber: number; importe_me: number | null; tc: number | null; fondo: string | null; persona: string | null };
export type AsientoLista = {
  id: string; numero: number; fecha: string; glosa: string; respaldo: string; extraordinario: boolean;
  anulacion: { numero: number; fecha: string; glosa: string } | null;
  lineas: LineaAsiento[];
};

export async function leerOpciones(supabase: SupabaseClient): Promise<Opciones> {
  const { data, error } = await supabase.rpc("asiento_manual_opciones");
  if (error) throw new Error(error.message);
  return data as Opciones;
}

// mes: AAAA-MM
export async function leerAsientos(supabase: SupabaseClient, mes: string): Promise<AsientoLista[]> {
  const { data, error } = await supabase.rpc("asientos_manuales", { p_mes: `${mes}-01` });
  if (error) throw new Error(error.message);
  return data as AsientoLista[];
}
