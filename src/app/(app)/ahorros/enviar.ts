import { revalidatePath } from "next/cache";
import { conPapel, papelValido, type Papel } from "@/lib/contingencia";
import { fallaDeRpc } from "@/lib/envio-servidor";
import { obtenerContexto } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import type { RespuestaDoc } from "../cuentas/acciones";

// Envío de un depósito o una devolución. No es un Server Action: solo lo llaman las acciones, con los datos ya validados.
// Un recibo de ahorro (depósito o devolución) como lo usa el formulario con clave.
export type Recibo = { operacion_id: string; serie: string; numero: number; importe: number; moneda: "BOB" | "USD"; anulado: boolean };
export type DeLaBase = Omit<Recibo, "importe"> & { total: number };
export const recibo = ({ total, ...a }: DeLaBase): Recibo => ({ ...a, importe: Number(total) });

// La clave la conserva la pantalla: repetirla devuelve lo ya registrado, sin duplicar. Quién puede qué lo decide la base.
export async function enviar(rpc: string, clave: string, datos: Record<string, unknown>, papel?: Papel | null): Promise<RespuestaDoc<Recibo>> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok") return { ok: false, motivo: "sesion" };
  if (typeof clave !== "string" || !UUID.test(clave) || !papelValido(papel)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const { data, error } = await (await crearCliente()).rpc(...conPapel(rpc, { p_clave: clave, p_datos: datos }, papel));
  if (error) {
    const f = fallaDeRpc(rpc, error);
    // La secretaria no entra a Configuración: el mensaje de la base, que la manda allí, no le sirve.
    return f.motivo === "sin_tasa" && ctx.rol === "SEC" ? { ok: false, motivo: "negocio", mensaje: "No hay ninguna tasa de cambio registrada: la registra Contabilidad." } : f;
  }
  revalidatePath("/ahorros", "layout");
  return { ok: true, doc: recibo(data as DeLaBase) };
}
