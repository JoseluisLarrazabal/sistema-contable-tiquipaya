import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";

// Lo que devuelve public.extracto_movs.
export type Cuenta = { id: string; codigo: string; nombre: string; banco: string | null; moneda: "BOB" | "USD" };
export type Movimiento = {
  id: string; fila: number; fecha: string; descripcion: string; numero_operacion: string | null;
  importe: number; saldo: number | null; anulada: boolean; anulada_motivo: string | null;
};
export type Extracto = {
  caja: Cuenta; desde: string; hasta: string;
  entradas: number; salidas: number; cantidad: number; anuladas: number; filas: Movimiento[];
};

export type Catalogo = { id: string; codigo: string; nombre: string; banco: string | null; numero_cuenta: string | null };

// Solo las cuentas de banco (app.caja con tipo = 'banco'): ahí es donde vive el dinero del banco, no en una tabla aparte.
export async function leerBancos(): Promise<Catalogo[] | { error: string; code?: string }> {
  const { data, error } = await (await crearCliente()).from("v_cajas_catalogo")
    .select("id,codigo,nombre,banco,numero_cuenta").eq("tipo", "banco").order("codigo");
  if (!error) return (data ?? []) as Catalogo[];
  const m = mensajeDeError(error);
  if (!m.esperado) console.error(`leerBancos: ${error.code ?? ""} ${error.message}`);
  return { code: error.code, error: m.esperado ? m.mensaje : "No se pudieron leer las cuentas de banco. Intenta de nuevo." };
}

export async function leerExtracto(caja: string, desde: string, hasta: string): Promise<{ datos: Extracto } | { error: string; code?: string }> {
  const r = await (await crearCliente()).rpc("extracto_movs", { p_caja_id: caja, p_desde: desde, p_hasta: hasta });
  if (!r.error) return { datos: r.data as Extracto };
  const m = mensajeDeError(r.error);
  if (!m.esperado) console.error(`extracto_movs: ${r.error.code ?? ""} ${r.error.message}`);
  return { code: r.error.code, error: m.esperado ? m.mensaje : "No se pudo leer el extracto. Intenta de nuevo; si sigue, avisa a la contadora." };
}
