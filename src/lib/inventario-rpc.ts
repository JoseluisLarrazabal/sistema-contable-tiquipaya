import { crearCliente } from "@/lib/supabase/server";
import { esSesion, fallaDeRpc, type MotivoFalla } from "./envio-servidor";
import { UUID } from "./socios-entrada";
import { conPapel, papelValido, type Papel } from "./contingencia";

// Los envíos con clave del inventario (venta, compra, existencia inicial, ajuste). Se llama solo desde las acciones de servidor: el permiso lo decide la RPC.
export type DocInventario = { operacion_id: string | null; asiento_id: string | null; importe: number; referencia: string; anulado: boolean };
export type RespuestaInventario = { ok: true; doc: DocInventario } | { ok: false; motivo: MotivoFalla; mensaje?: string; campo?: string };
export type ConsultaInventario = { ok: true; doc: DocInventario | null } | { ok: false; motivo: "sesion" | "servicio" };

export async function enviarInventario(rpc: string, clave: string, v: { ok: true; datos: Record<string, unknown> } | { ok: false; campo: string; error: string }, papel?: Papel | null): Promise<RespuestaInventario> {
  if (typeof clave !== "string" || !UUID.test(clave) || !papelValido(papel)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await (await crearCliente()).rpc(...conPapel(rpc, { p_clave: clave, p_datos: v.datos }, papel));
  // La boleta repetida se confirma en la pantalla: llega como un campo para que ofrezca hacerlo.
  if (error) return error.hint === "boleta_repetida" ? { ...fallaDeRpc(rpc, error), motivo: "entrada", campo: "repetida" } : fallaDeRpc(rpc, error);
  return { ok: true, doc: data as DocInventario };
}

export async function consultarInventario(tipo: "venta" | "compra" | "inicial" | "ajuste", clave: string): Promise<ConsultaInventario> {
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("inventario_consultar", { p_tipo: tipo, p_clave: clave });
  if (error) {
    if (esSesion(error.code ?? "", error.message)) return { ok: false, motivo: "sesion" };
    console.error(`inventario_consultar: ${error.code} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, doc: (data as DocInventario | null) ?? null };
}
