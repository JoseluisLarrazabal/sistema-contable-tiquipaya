"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { fecha, Invalida, modalidad, placa, texto, tipoPersona, uuid, uuidOpcional } from "@/lib/socios-entrada";

export type Estado = { ok?: string; error?: string };
type Resultado = { ok: string; ir?: string };

// Cada acción se autoriza sola (el proxy no cubre las Server Actions) y valida la forma de la entrada; las reglas de negocio las decide la BD.
function accion(hacer: (f: FormData, rpc: (nombre: string, args: Record<string, unknown>) => Promise<unknown>) => Promise<Resultado>) {
  return async (f: FormData): Promise<Estado> => {
    await exigirRol("CON", "ADM");
    let r: Resultado;
    try {
      r = await hacer(f, async (nombre, args) => {
        const supabase = await crearCliente();
        const { data, error } = await supabase.rpc(nombre, args);
        if (error) {
          if (error.code === "P0001" || error.code === "P0002") throw new Invalida(error.message);
          if (error.code === "42501") throw new Invalida("No tienes permiso.");
          throw new Error(error.message);
        }
        return data;
      });
    } catch (e) {
      if (e instanceof Invalida) return { error: e.message };
      return { error: "No se pudo guardar. Revisa la conexión e intenta de nuevo." };
    }
    revalidatePath("/socios", "layout");
    if (r.ir) redirect(r.ir);
    return { ok: r.ok };
  };
}

const motivo = (f: FormData, obligatorio = false) => texto(f, "motivo", "Motivo", 200, obligatorio);

export const guardarPersona = accion(async (f, rpc) => {
  const id = uuidOpcional(f, "id");
  const nombre = texto(f, "nombre", "Nombre", 120, true);
  const tipo = tipoPersona(f, "tipo");
  const documento = texto(f, "documento", "Documento", 30);
  const telefono = texto(f, "telefono", "Teléfono", 30);
  const codigo = id ? null : texto(f, "codigo", "Código", 20);
  // En edición '' borra el documento o el teléfono; en alta, null y '' dan lo mismo.
  const nuevo = await rpc("guardar_persona", { p_id: id, p_codigo: codigo, p_nombre: nombre, p_documento: documento ?? "", p_tipo: tipo, p_telefono: telefono ?? "" });
  return id ? { ok: "Datos guardados." } : { ok: "Persona registrada.", ir: `/socios/persona/${nuevo as string}` };
});

export const afiliar = accion(async (f, rpc) => {
  await rpc("afiliar", { p_persona_id: uuid(f, "persona"), p_linea_id: uuid(f, "linea", "Elige la línea."), p_desde: fecha(f, "desde") });
  return { ok: "Afiliación registrada." };
});

export const darBajaAfiliacion = accion(async (f, rpc) => {
  await rpc("dar_baja_afiliacion", { p_afiliacion_id: uuid(f, "afiliacion"), p_hasta: fecha(f, "hasta"), p_motivo: motivo(f) });
  return { ok: "Baja registrada." };
});

export const registrarVehiculo = accion(async (f, rpc) => {
  const id = await rpc("registrar_vehiculo", {
    p_codigo: texto(f, "codigo", "Código", 20), p_modalidad: modalidad(f, "modalidad"), p_linea_id: uuidOpcional(f, "linea"),
    p_placa: placa(f, "placa"), p_titular_id: uuid(f, "persona", "Elige el titular."), p_desde: fecha(f, "desde"),
  });
  return { ok: "Vehículo registrado.", ir: `/socios/vehiculo/${id as string}` };
});

export const cambiarPlaca = accion(async (f, rpc) => {
  await rpc("cambiar_placa", { p_vehiculo_id: uuid(f, "vehiculo"), p_placa: placa(f, "placa"), p_desde: fecha(f, "desde"), p_motivo: motivo(f) });
  return { ok: "Placa cambiada. La anterior queda en el historial." };
});

export const transferirVehiculo = accion(async (f, rpc) => {
  await rpc("transferir_vehiculo", { p_vehiculo_id: uuid(f, "vehiculo"), p_persona_id: uuid(f, "persona", "Elige el nuevo titular."), p_desde: fecha(f, "desde"), p_motivo: motivo(f) });
  return { ok: "Titular cambiado. El anterior queda en el historial." };
});

export const darBajaVehiculo = accion(async (f, rpc) => {
  await rpc("dar_baja_vehiculo", { p_vehiculo_id: uuid(f, "vehiculo"), p_fecha: fecha(f, "desde"), p_motivo: motivo(f) });
  return { ok: "Vehículo dado de baja." };
});

export const guardarVehiculo = accion(async (f, rpc) => {
  await rpc("guardar_vehiculo", { p_id: uuid(f, "vehiculo"), p_codigo: texto(f, "codigo", "Código", 20), p_linea_id: uuidOpcional(f, "linea"), p_modalidad: modalidad(f, "modalidad") });
  return { ok: "Datos guardados." };
});

export const reactivarVehiculo = accion(async (f, rpc) => {
  await rpc("reactivar_vehiculo", {
    p_id: uuid(f, "vehiculo"), p_placa: placa(f, "placa"), p_titular_id: uuid(f, "persona", "Elige el titular."), p_desde: fecha(f, "desde"), p_motivo: motivo(f, true),
  });
  return { ok: "Vehículo reactivado." };
});

export const corregirPlaca = accion(async (f, rpc) => {
  await rpc("corregir_placa", { p_vehiculo_id: uuid(f, "vehiculo"), p_placa: placa(f, "placa"), p_desde: null, p_motivo: motivo(f, true) });
  return { ok: "Placa corregida." };
});

export const corregirTitular = accion(async (f, rpc) => {
  await rpc("corregir_titular", { p_vehiculo_id: uuid(f, "vehiculo"), p_persona_id: uuid(f, "persona", "Elige el titular correcto."), p_desde: null, p_motivo: motivo(f, true) });
  return { ok: "Titular corregido." };
});
