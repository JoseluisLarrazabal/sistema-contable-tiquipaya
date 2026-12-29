"use server";

import { crearAccion } from "@/lib/accion";
import { aBs, parsearMonto } from "@/lib/dinero";
import { entero, fecha, Invalida, maxDesdeDerecho, modalidad, numeroMovil, placa, texto, tipoPersona, uuid, uuidOpcional } from "@/lib/socios-entrada";

const accion = crearAccion("socios", "/socios", "CON", "ADM");

const motivo = (f: FormData, obligatorio = false) => texto(f, "motivo", "Motivo", 200, obligatorio);

export const guardarPersona = accion(async (f, rpc) => {
  const id = uuidOpcional(f, "id");
  const nombre = texto(f, "nombre", "Nombre", 120, true);
  const tipo = tipoPersona(f, "tipo");
  const documento = texto(f, "documento", "Documento", 30);
  const telefono = texto(f, "telefono", "Teléfono", 30);
  const direccion = texto(f, "direccion", "Dirección", 200);
  const nacimiento = fecha(f, "fecha_nacimiento");
  const tipoIngreso = texto(f, "tipo_ingreso", "Tipo de ingreso", 60);
  const codigo = id ? null : texto(f, "codigo", "Código", 20);
  // En edición '' borra el documento, el teléfono, la dirección, la fecha de nacimiento o el tipo de ingreso; en alta, null y '' dan lo mismo.
  const datos = { p_codigo: codigo, p_nombre: nombre, p_documento: documento ?? "", p_tipo: tipo, p_telefono: telefono ?? "", p_direccion: direccion ?? "", p_fecha_nacimiento: nacimiento ?? "", p_tipo_ingreso: tipoIngreso ?? "" };
  if (id) {
    await rpc("guardar_persona", { p_id: id, ...datos });
    return { ok: "Datos guardados." };
  }
  const nuevo = await rpc("guardar_persona", { p_id: null, ...datos });
  return { ok: "Persona registrada.", ir: `/socios/persona/${nuevo as string}` };
});

export const afiliar = accion(async (f, rpc) => {
  await rpc("afiliar", { p_persona_id: uuid(f, "persona"), p_linea_id: uuid(f, "linea", "Elige la categoría."), p_desde: fecha(f, "desde") });
  return { ok: "Afiliación registrada." };
});

export const darBajaAfiliacion = accion(async (f, rpc) => {
  const persona = uuid(f, "persona");
  await rpc("dar_baja_afiliacion", { p_afiliacion_id: uuid(f, "afiliacion"), p_hasta: fecha(f, "hasta"), p_motivo: motivo(f) });
  // Al quedar sin afiliación abierta el formulario desaparece: la confirmación va en la página (?aviso=baja).
  return { ok: "Baja registrada.", ir: `/socios/persona/${persona}?aviso=baja` };
});

export const darBajaSocio = accion(async (f, rpc) => {
  const persona = uuid(f, "persona");
  await rpc("dar_baja_socio", { p_persona: persona, p_fecha: fecha(f, "desde"), p_motivo: motivo(f, true) });
  return { ok: "Baja registrada.", ir: `/socios/persona/${persona}?aviso=baja` };
});

const anio = (f: FormData) => (f.get("anio") ? entero(f, "anio", "Año", 1950, 2100) : null);

export const registrarVehiculo = accion(async (f, rpc) => {
  const datos = {
    p_codigo: texto(f, "codigo", "Código", 20), p_modalidad: modalidad(f, "modalidad"), p_linea_id: uuidOpcional(f, "linea"),
    p_placa: placa(f, "placa"), p_titular_id: uuid(f, "persona", "Elige el titular."), p_desde: fecha(f, "desde"),
    p_es_doble: f.get("es_doble") === "true", p_nro_movil: numeroMovil(f),
    p_anio: anio(f), p_modelo: texto(f, "modelo", "Modelo", 60),
  };
  // El ahorro habitual se comprueba antes de registrar: si no vale, no se crea nada.
  const escrito = String(f.get("ahorro") ?? "").trim();
  const ahorro = escrito ? parsearMonto(escrito) : null;
  if (escrito && (ahorro === null || ahorro < 10)) throw new Invalida("Escribe el ahorro por semana como 10, 10,50 o 1.234,00, desde 0,10, o déjalo vacío. No se registró el vehículo.", "ahorro");
  // Con la casilla, el alta y la marca van en la misma transacción.
  const id = f.get("derecho") === "on"
    ? await rpc("registrar_vehiculo_derecho", { ...datos, p_motivo: texto(f, "derecho_motivo", "Carta o solicitud", 200, true), p_derecho_desde: fecha(f, "derecho_desde", maxDesdeDerecho()) })
    : await rpc("registrar_vehiculo", datos);
  if (ahorro !== null) {
    try {
      await rpc("guardar_ahorro_habitual", { p_persona: datos.p_titular_id, p_importe: aBs(ahorro), p_vehiculo: id });
    } catch {
      // Sin «ir»: el aviso tiene que verse. El vehículo ya está; repetir el alta lo rechazaría la placa.
      return { ok: `Vehículo ${datos.p_placa} registrado, pero el ahorro habitual NO se guardó: ponlo en la ficha del vehículo.`, alerta: true };
    }
  }
  return { ok: "Vehículo registrado.", ir: `/socios/vehiculo/${id as string}` };
});

export const marcarDerechoTrabajo = accion(async (f, rpc) => {
  const activar = f.get("activar") === "true";
  await rpc("marcar_derecho_trabajo", { p_vehiculo: uuid(f, "vehiculo"), p_activar: activar, p_desde: fecha(f, "desde", maxDesdeDerecho()), p_motivo: texto(f, "motivo", "Carta o solicitud", 200, true) });
  return { ok: activar ? "Paga derecho al trabajo." : "Vuelve a la hoja de ruta." };
});

export const cambiarPlaca = accion(async (f, rpc) => {
  await rpc("cambiar_placa", { p_vehiculo_id: uuid(f, "vehiculo"), p_placa: placa(f, "placa"), p_desde: fecha(f, "desde"), p_motivo: motivo(f) });
  return { ok: "Herramienta cambiada. La placa anterior queda en el historial." };
});

export const cambiarCategoria = accion(async (f, rpc) => {
  await rpc("cambiar_categoria", { p_vehiculo: uuid(f, "vehiculo"), p_linea: uuid(f, "linea", "Elige la categoría."), p_desde: fecha(f, "desde"), p_motivo: motivo(f, true) });
  return { ok: "Categoría cambiada. La anterior queda en el historial." };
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
  const mod = modalidad(f, "modalidad");
  // El campo del móvil solo existe en radio móvil: ahí '' lo borra; en las demás no se manda y la base lo quita.
  const movil = mod === "radio_movil" ? (numeroMovil(f) ?? "") : null;
  await rpc("guardar_vehiculo", { p_id: uuid(f, "vehiculo"), p_codigo: texto(f, "codigo", "Código", 20), p_linea_id: null, p_modalidad: mod, p_anio: anio(f) ?? 0, p_modelo: texto(f, "modelo", "Modelo", 60) ?? "", p_nota: texto(f, "nota", "Notas", 500) ?? "", p_es_doble: f.get("es_doble") === "true", p_nro_movil: movil });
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

// Hojas o semanas que el vehículo pagó en el sistema anterior, o su exención con motivo: solo Contabilidad (la base lo exige).
const accionCon = crearAccion("socios", "/socios", "CON");
export const guardarHojasPrevias = accionCon(async (f, rpc) => {
  const vehiculo = uuid(f, "vehiculo");
  const gestion = entero(f, "gestion", "Gestión", 2000, 2200);
  const exento = f.get("exento") === "on";
  const hojas = exento ? 0 : entero(f, "hojas", "Cantidad", 0, 52);
  const motivo = texto(f, "motivo", "Motivo", 200, exento);
  await rpc("guardar_hojas_previas", { p_vehiculo: vehiculo, p_gestion: gestion, p_hojas: hojas, p_exento: exento, p_motivo: motivo });
  return { ok: exento ? `Gestión ${gestion}: exento, guardado.` : `Gestión ${gestion}: ${hojas} ${hojas === 1 ? "semana guardada" : "semanas guardadas"}.` };
});

export const autorizarCompra = accionCon(async (f, rpc) => {
  await rpc("autorizar_compra_hojas", { p_vehiculo: uuid(f, "vehiculo"), p_motivo: motivo(f, true) });
  return { ok: "Autorizado a seguir comprando." };
});

export const retirarAutorizacion = accionCon(async (f, rpc) => {
  await rpc("retirar_autorizacion_hojas", { p_vehiculo: uuid(f, "vehiculo"), p_motivo: motivo(f, true) });
  return { ok: "Autorización retirada." };
});

// Bloqueo: solo Contabilidad y siempre con motivo (la base lo exige).
export const bloquearSocio = accionCon(async (f, rpc) => {
  // «ninguno»: la persona sin vehículo, para los que registre desde ahora.
  const vehiculo = f.get("vehiculo") === "ninguno" ? null : uuid(f, "vehiculo", "Elige qué se bloquea.");
  await rpc("bloquear_socio", { p_persona: uuid(f, "persona"), p_vehiculo: vehiculo, p_motivo: motivo(f, true) });
  return { ok: "Bloqueado." };
});

export const desbloquearSocio = accionCon(async (f, rpc) => {
  await rpc("desbloquear_socio", { p_bloqueo: uuid(f, "bloqueo"), p_motivo: motivo(f, true) });
  return { ok: "Desbloqueado." };
});
