"use server";

import { crearAccion } from "@/lib/accion";
import { Invalida, texto, uuid } from "@/lib/socios-entrada";

const accion = crearAccion("cierre-gestion", "/contabilidad", "CON", "ADM");
const soloAdm = crearAccion("cierre-gestion", "/contabilidad", "ADM");
// Se escriben en varios renglones y se guardan en uno, como los demás textos.
const parrafo = (f: FormData, k: string, etiqueta: string) => {
  f.set(k, String(f.get(k) ?? "").replace(/\s+/g, " "));
  return texto(f, k, etiqueta, 1000, true);
};
const anio = (f: FormData) => {
  const v = String(f.get("anio") ?? "");
  if (!/^\d{4}$/.test(v)) throw new Invalida("Recarga la página e intenta de nuevo.");
  return Number(v);
};

export const iniciarAjustes = accion(async (f, rpc) => {
  await rpc("iniciar_ajustes", { p_anio: anio(f) });
  return { ok: "La gestión está en ajustes." };
});

export const marcarAjuste = accion(async (f, rpc) => {
  const tipo = String(f.get("tipo") ?? "") || null;
  await rpc("marcar_ajuste_cierre", { p_asiento: uuid(f, "asiento"), p_tipo: tipo });
  return { ok: tipo ? "Marcado como ajuste de cierre." : "Ya no cuenta como ajuste de cierre." };
});

export const enviarARevision = accion(async (f, rpc) => {
  await rpc("enviar_a_revision", { p_anio: anio(f) });
  return { ok: "Enviada a revisión. Sus meses y sus notas ya no se cambian." };
});

export const observar = soloAdm(async (f, rpc) => {
  await rpc("observar_eeff", { p_anio: anio(f), p_texto: parrafo(f, "texto", "Observación") });
  return { ok: "Observación registrada." };
});

export const responder = accion(async (f, rpc) => {
  await rpc("responder_observacion", { p_id: uuid(f, "id"), p_respuesta: parrafo(f, "respuesta", "Respuesta") });
  return { ok: "Respuesta guardada." };
});

export const resolver = soloAdm(async (f, rpc) => {
  await rpc("resolver_observacion", { p_id: uuid(f, "id") });
  return { ok: "Observación resuelta." };
});

export const devolver = soloAdm(async (f, rpc) => {
  await rpc("devolver_a_ajustes", { p_anio: anio(f), p_motivo: texto(f, "motivo", "Motivo", 300, true) });
  return { ok: "Devuelta a ajustes. Ya se pueden reabrir sus meses." };
});

export const aprobar = soloAdm(async (f, rpc) => {
  await rpc("aprobar_eeff", { p_anio: anio(f), p_firmante: texto(f, "firmante", "Nombre de quien firma", 120, true), p_matricula: texto(f, "matricula", "Matrícula profesional", 40, true) });
  return { ok: "Estados financieros aprobados. Falta cerrar la gestión." };
});

export const cerrarGestion = accion(async (f, rpc) => {
  await rpc("cerrar_gestion", { p_anio: anio(f) });
  return { ok: "Gestión cerrada." };
});

export const reabrirGestion = soloAdm(async (f, rpc) => {
  await rpc("reabrir_gestion", { p_anio: anio(f), p_motivo: texto(f, "motivo", "Motivo", 300, true) });
  return { ok: "Gestión reabierta: vuelve a ajustes." };
});

export const emitir = soloAdm(async (f, rpc) => {
  const id = await rpc("emitir_eeff", { p_anio: anio(f) });
  return { ok: "Estados financieros emitidos.", ir: `/contabilidad/gestion/emitido/${id}` };
});
