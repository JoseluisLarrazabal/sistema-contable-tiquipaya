import "server-only";
import type { Emitido } from "@/lib/eeff";
import { crearCliente } from "@/lib/supabase/server";

// null: no existe o no se emitió.
export async function leerEmitido(id: string): Promise<Emitido | null> {
  const { data, error } = await (await crearCliente()).rpc("eeff_emitido", { p_id: id });
  if (error?.code === "P0002") return null;
  if (error) throw new Error(`eeff-emitido: ${error.message}`);
  return data as Emitido;
}
