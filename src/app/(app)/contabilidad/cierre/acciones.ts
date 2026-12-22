"use server";

import { revalidatePath } from "next/cache";
import { fallaDeRpc } from "@/lib/envio-servidor";
import { validarMotivo } from "@/lib/obligaciones-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { leerCierre, type Cierre, type EstadoMes } from "./datos";

async function rol() {
  const ctx = await obtenerContexto();
  return ctx.tipo === "ok" ? ctx.rol : null;
}

export async function releerCierre(anio: number): Promise<{ ok: true; cierre: Cierre } | { ok: false }> {
  const r = await rol();
  if ((r !== "CON" && r !== "ADM") || !Number.isInteger(anio)) return { ok: false };
  try {
    return { ok: true, cierre: await leerCierre(await crearCliente(), anio) };
  } catch (e) {
    console.error("cierre de mes:", e);
    return { ok: false };
  }
}

// reabrir = de cerrado a abierto: solo ADM y con motivo. Las transiciones válidas las decide la base.
export async function cambiarMes(periodo: string, estado: EstadoMes, motivo: string, reabrir: boolean): Promise<{ ok: true } | { ok: false; error: string }> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false, error: "Tu sesión terminó o tu cuenta ya no tiene acceso." };
  if (typeof periodo !== "string" || !UUID.test(periodo) || !["abierto", "en_revision", "cerrado"].includes(estado)) return { ok: false, error: "Recarga la página e intenta de nuevo." };
  let m: string | null = null;
  if (reabrir === true) {
    if (r !== "ADM") return { ok: false, error: "Solo el administrador reabre un mes cerrado." };
    const v = validarMotivo(motivo);
    if (!v.ok) return { ok: false, error: "Escribe el motivo para reabrir el mes (de 5 a 300 letras)." };
    m = v.v;
  }
  const { error } = await (await crearCliente()).rpc("cambiar_estado_periodo", { p_periodo_id: periodo, p_estado: estado, p_motivo: m });
  if (error) {
    if (/^transición no permitida/.test(error.message)) return { ok: false, error: "El mes ya cambió de estado en otro puesto. Cierra y revisa la lista." };
    const f = fallaDeRpc("cambiar_estado_periodo", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : "No se pudo confirmar el cambio. Cierra y revisa la lista antes de repetirlo.") };
  }
  revalidatePath("/contabilidad", "layout");
  return { ok: true };
}
