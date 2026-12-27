"use server";

import { crearCliente } from "@/lib/supabase/server";
import { UUID } from "@/lib/socios-entrada";
import type { CajaCobro } from "@/lib/cajas-cobro";

// null: no se pudo leer (la pantalla lo dice y la base usa la habitual).
export async function cajasDeCobro(usuario: string | null): Promise<CajaCobro[] | null> {
  if (usuario !== null && !UUID.test(usuario)) return null;
  const { data, error } = await (await crearCliente()).rpc("cajas_cobro", usuario ? { p_usuario: usuario } : {});
  if (error) {
    console.error(`cajas_cobro: ${error.code ?? ""} ${error.message}`);
    return null;
  }
  return data as CajaCobro[];
}
