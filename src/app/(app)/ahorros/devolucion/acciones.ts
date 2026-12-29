"use server";

import { revalidatePath } from "next/cache";
import { crearAccion } from "@/lib/accion";
import { fallaDeRpc } from "@/lib/envio-servidor";
import { fechaReal } from "@/lib/fechas";
import { obtenerContexto } from "@/lib/sesion";
import { Invalida, texto, UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { validarDevolucion, type EntradaDevolucion } from "@/lib/tesoreria-entrada";
import type { RespuestaConsulta, RespuestaDoc } from "../../cuentas/acciones";
import { consultarAhorro, type Ahorro } from "../acciones";

export type Devuelto = { operacion_id: string; serie: string; numero: number; importe: number; moneda: "BOB" | "USD"; anulado: boolean };
const devuelto = ({ total, ...a }: Ahorro): Devuelto => ({ ...a, importe: Number(total) });

const RUTA = "/ahorros/devolucion";
const accion = crearAccion("ahorros", RUTA, "CON", "ADM");

export const guardarCampana = accion(async (f, rpc) => {
  const dia = (k: string) => {
    const v = String(f.get(k) ?? "");
    if (!fechaReal(v)) throw new Invalida("Escribe una fecha válida.", k);
    return v;
  };
  const desde = dia("desde"), hasta = dia("hasta");
  if (hasta < desde) throw new Invalida("El último día no puede ser anterior al primero.", "hasta");
  await rpc("guardar_campana_ahorro", { p_desde: desde, p_hasta: hasta, p_comunicado: texto(f, "comunicado", "Comunicado", 200, true) });
  return { ok: "Fechas guardadas." };
});

// La clave la conserva la pantalla: repetirla devuelve lo ya registrado, sin duplicar. Quién puede qué lo decide la base.
export async function registrarDevolucion(clave: string, entrada: EntradaDevolucion): Promise<RespuestaDoc<Devuelto>> {
  const ctx = await obtenerContexto();
  if (ctx.tipo !== "ok") return { ok: false, motivo: "sesion" };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = validarDevolucion(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await (await crearCliente()).rpc("registrar_devolucion_ahorro", { p_clave: clave, p_datos: v.datos });
  if (error) {
    const f = fallaDeRpc("registrar_devolucion_ahorro", error);
    // La secretaria no entra a Configuración: el mensaje de la base, que la manda allí, no le sirve.
    return f.motivo === "sin_tasa" && ctx.rol === "SEC" ? { ok: false, motivo: "negocio", mensaje: "No hay ninguna tasa de cambio registrada: la registra Contabilidad." } : f;
  }
  revalidatePath(RUTA);
  return { ok: true, doc: devuelto(data as Ahorro) };
}

// La clave de la devolución es de la misma familia que la del ahorro.
export async function consultarDevolucion(clave: string): Promise<RespuestaConsulta<Devuelto>> {
  const r = await consultarAhorro(clave);
  if (!r.ok) return r;
  if (r.ahorro) revalidatePath(RUTA);
  return { ok: true, doc: r.ahorro && devuelto(r.ahorro) };
}
