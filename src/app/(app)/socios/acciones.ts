"use server";

import { revalidatePath } from "next/cache";
import { crearCliente } from "@/lib/supabase/server";
import { exigirRol } from "@/lib/sesion";
import { MENSAJE_GENERICO, mensajeDeError } from "@/lib/errores";
import { fecha, Invalida, modalidad, placa, texto, tipoPersona, uuid, uuidOpcional } from "@/lib/socios-entrada";

// ir: el cliente navega ahí (router.push) en vez de redirect() desde la acción, que su try/catch vería como fallo.
export type Estado = { ok?: string; error?: string; ir?: string };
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
          const { mensaje, esperado } = mensajeDeError(error);
          if (!esperado) console.error(`[socios] rpc ${nombre} falló: ${error.code} ${error.message}`);
          throw new Invalida(mensaje);
        }
        return data;
      });
    } catch (e) {
      if (e instanceof Invalida) return { error: e.message };
      console.error("[socios] acción falló:", e);
      return { error: MENSAJE_GENERICO };
    }
    revalidatePath("/socios", "layout");
    return r;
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
  const persona = uuid(f, "persona");
  await rpc("dar_baja_afiliacion", { p_afiliacion_id: uuid(f, "afiliacion"), p_hasta: fecha(f, "hasta"), p_motivo: motivo(f) });
  // Al quedar sin afiliación abierta el formulario desaparece: la confirmación va en la página (?aviso=baja).
  return { ok: "Baja registrada.", ir: `/socios/persona/${persona}?aviso=baja` };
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
  const vehiculo = uuid(f, "vehiculo");
  await rpc("dar_baja_vehiculo", { p_vehiculo_id: vehiculo, p_fecha: fecha(f, "desde"), p_motivo: motivo(f) });
  return { ok: "Vehículo dado de baja.", ir: `/socios/vehiculo/${vehiculo}?aviso=baja` };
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
  await rpc("corregir_placa", { p_vehiculo_id: uuid(f, "vehiculo"), p_placa: placa(f, "placa"), p_desde: fecha(f, "desde"), p_motivo: motivo(f, true) });
  return { ok: "Placa corregida." };
});

export const corregirTitular = accion(async (f, rpc) => {
  await rpc("corregir_titular", { p_vehiculo_id: uuid(f, "vehiculo"), p_persona_id: uuid(f, "persona", "Elige el titular correcto."), p_desde: fecha(f, "desde"), p_motivo: motivo(f, true) });
  return { ok: "Titular corregido." };
});
