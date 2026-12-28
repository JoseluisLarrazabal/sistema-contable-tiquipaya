import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";

// Lo que devuelve public.conciliacion. Los campos *_me solo llegan en las cuentas en dólares.
export type Grupo = "ahorro" | "deudas" | "materiales" | "cajas";
export type Movimiento = {
  causa: "sin_asiento" | "anulacion" | "sin_socio" | "sin_deuda" | "solo_libro" | "sin_linea" | "importe" | "extraordinario";
  fecha: string; libro: number; detalle: number; importe: number; libro_me?: number; detalle_me?: number; importe_me?: number;
  recibo?: string; asiento?: number; persona?: string; deuda?: string; articulos?: string; caja?: string;
  asiento_id?: string; cuenta_id?: string; obligacion_id?: string; articulo?: string; caja_id?: string;
  glosa?: string; respaldo?: string;
};
export type Cuenta = {
  codigo: string; nombre: string; moneda: "BOB" | "USD"; cuenta_id?: string; coincide: boolean; estado: "coincide" | "extraordinario" | "no_coincide";
  libro: number; detalle: number; diferencia: number; libro_me?: number; detalle_me?: number; diferencia_me?: number;
  sin_explicar: number; sin_explicar_me?: number; faltan: number; faltan_importe: number; faltan_importe_me?: number;
  movimientos: Movimiento[];
};
export type Conciliacion = { corte: string; cuentas: number; diferencias: number; extraordinarias: number; grupos: { grupo: Grupo; cuentas: Cuenta[] }[] };

export async function leerConciliacion(corte: string): Promise<{ datos: Conciliacion } | { error: string; code?: string }> {
  const r = await (await crearCliente()).rpc("conciliacion", { p_corte: corte });
  if (!r.error) return { datos: r.data as Conciliacion };
  const m = mensajeDeError(r.error);
  if (!m.esperado) console.error(`conciliacion: ${r.error.code ?? ""} ${r.error.message}`);
  return { error: m.esperado ? m.mensaje : "No se pudo comparar. Intenta de nuevo; si sigue igual, avisa a soporte.", code: r.error.code };
}
