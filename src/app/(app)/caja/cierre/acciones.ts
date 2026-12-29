"use server";

import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { LECTURA } from "@/lib/menu";
import { mensajeDeError, MENSAJE_GENERICO } from "@/lib/errores";
import { fechaReal } from "@/lib/fechas";
import { UUID } from "@/lib/socios-entrada";
import type { EstadoCierre, Pases } from "@/lib/cierre";
import type { Rol } from "@/lib/menu";

// definitiva = la base respondió (hecho o rechazado): la clave del envío ya no hace falta. Si no, se conserva y repetir no duplica.
export type RespuestaCierre = { definitiva: boolean; error?: string; estado?: EstadoCierre };

// La auxiliar precierra, reabre y cierra solo sus cajas: cuáles son lo decide la base.
// Cada acción se autoriza sola (el proxy no cubre las Server Actions) y, pase lo que pase, relee el estado: otro puesto pudo cambiarlo.
async function ejecutar(roles: Rol[], nombre: string | null, args: Record<string, unknown> = {}): Promise<RespuestaCierre> {
  await exigirRol(...roles);
  const supabase = await crearCliente();
  let definitiva = true;
  let error: string | undefined;
  if (nombre) {
    const r = await supabase.rpc(nombre, args);
    if (r.error) {
      const m = mensajeDeError(r.error);
      if (!m.esperado) console.error(`${nombre}: ${r.error.code} ${r.error.message}`);
      definitiva = m.esperado;
      error = m.mensaje;
    }
  }
  const leido = await supabase.rpc("cierre_estado");
  if (leido.error) console.error(`cierre_estado: ${leido.error.code} ${leido.error.message}`);
  return { definitiva, error, estado: leido.error ? undefined : (leido.data as EstadoCierre) };
}

const mala = async (): Promise<RespuestaCierre> => ({ definitiva: true, error: MENSAJE_GENERICO });

export async function leerCierre() {
  return ejecutar(["AUX", ...LECTURA], null);
}
export async function hacerPrecierre(clave: string, fecha: string) {
  if (!UUID.test(clave) || !fechaReal(fecha)) return mala();
  return ejecutar(["CON", "ADM", "AUX"], "precierre_dia", { p_clave: clave, p_fecha: fecha });
}
export async function reabrirDia(clave: string, precierre: string, motivo: string) {
  if (!UUID.test(clave) || !UUID.test(precierre) || typeof motivo !== "string") return mala();
  return ejecutar(["CON", "ADM", "AUX"], "reabrir_dia", { p_clave: clave, p_precierre: precierre, p_motivo: motivo });
}
// Preparar y autorizar en un solo paso: la contadora hace ambas cosas.
export async function registrarAjuste(clave: string, conteo: string, motivo: string, respaldo: string) {
  if (!UUID.test(clave) || !UUID.test(conteo) || typeof motivo !== "string" || typeof respaldo !== "string") return mala();
  return ejecutar(["CON", "ADM"], "registrar_ajuste", { p_clave: clave, p_conteo: conteo, p_motivo: motivo, p_respaldo: respaldo });
}
// Los ajustes que quedaron preparados antes. Quién los registra lo decide solo la base (app.puede_autorizar_ajuste).
export async function autorizarAjuste(ajuste: string) {
  if (!UUID.test(ajuste)) return mala();
  return ejecutar(["CON", "ADM"], "autorizar_ajuste", { p_ajuste: ajuste });
}
export async function cambiarFechaPase(operacion: string, fecha: string, motivo: string) {
  if (!UUID.test(operacion) || !fechaReal(fecha) || typeof motivo !== "string") return mala();
  return ejecutar(["CON", "ADM"], "cambiar_fecha_pase", { p_operacion: operacion, p_fecha: fecha, p_motivo: motivo });
}
export async function cerrarDia(clave: string, precierre: string, pases: Pases) {
  const buenos = typeof pases === "object" && pases !== null && Object.entries(pases).every(([k, v]) =>
    UUID.test(k) && typeof v === "object" && v !== null && Number.isFinite(v.importe) && v.importe > 0 && UUID.test(v.destino) && fechaReal(v.fecha) && typeof v.glosa === "string");
  if (!UUID.test(clave) || !UUID.test(precierre) || !buenos) return mala();
  return ejecutar(["CON", "ADM", "AUX"], "cerrar_dia", { p_clave: clave, p_precierre: precierre, p_pases: pases });
}
