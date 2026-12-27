"use server";

import { validarVenta, type EntradaVenta } from "@/lib/inventario-entrada";
import { esFechaReal } from "@/lib/cobro-entrada";
import type { Papel } from "@/lib/contingencia";
import { consultarInventario, enviarInventario, type ConsultaInventario, type RespuestaInventario } from "@/lib/inventario-rpc";
import { crearCliente } from "@/lib/supabase/server";
import { obtenerContexto } from "@/lib/sesion";
import { leerVenta, type Lectura } from "./datos";

export async function registrarVenta(clave: string, entrada: EntradaVenta, papel?: Papel | null): Promise<RespuestaInventario> {
  return enviarInventario("vender", clave, validarVenta(entrada), papel);
}

export async function consultarVenta(clave: string): Promise<ConsultaInventario> {
  return consultarInventario("venta", clave);
}

// Relee sin recargar la página. null: no se pudo leer (la pantalla conserva lo que tenía y lo dice).
export async function releerVenta(fecha?: string, cobro?: string): Promise<Lectura | null> {
  try {
    const ctx = await obtenerContexto();
    if (ctx.tipo !== "ok") return null;
    return await leerVenta(await crearCliente(), ctx.rol, esFechaReal(fecha ?? "") ? fecha : undefined, cobro);
  } catch (e) {
    console.error("vender:", e);
    return null;
  }
}
