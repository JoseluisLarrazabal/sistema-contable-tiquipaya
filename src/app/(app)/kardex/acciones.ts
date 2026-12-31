"use server";

import { crearAccion } from "@/lib/accion";
import { Invalida } from "@/lib/socios-entrada";

// Entrega del Canastón y pagos anteriores al sistema: Administración y Contabilidad. La base decide si se puede.
const accion = crearAccion("canaston", "/kardex", "ADM", "CON");
const dato = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

// La única condonación del sistema: semanas de hoja de ruta, solo Contabilidad.
const condona = crearAccion("kardex", "/kardex", "CON");
export const marcarCondonada = condona(async (f, rpc) => {
  const semana = Number(dato(f, "semana"));
  const condonada = dato(f, "condonada") === "si";
  await rpc("condonar_hoja", { p_vehiculo: dato(f, "vehiculo"), p_gestion: Number(dato(f, "gestion")), p_semana: semana, p_condonada: condonada, p_motivo: dato(f, "motivo") });
  return { ok: condonada ? `Semana ${semana} condonada.` : `La semana ${semana} vuelve a «${dato(f, "libre") === "Por venir" ? "Por venir" : "Sin pagar"}».` };
});

export const entregarCanaston = accion(async (f, rpc) => {
  const r = await rpc("entregar_canaston", { p_vehiculo: dato(f, "vehiculo"), p_gestion: Number(dato(f, "gestion")), p_observacion: dato(f, "observacion") || null });
  return { ok: `${(r as { medio?: boolean })?.medio ? "Medio Canastón" : "Canastón"} entregado: ${dato(f, "placa")}.` };
});

export const anularEntrega = accion(async (f, rpc) => {
  await rpc("anular_entrega_canaston", { p_id: dato(f, "id"), p_motivo: dato(f, "motivo") });
  return { ok: `Entrega anulada: ${dato(f, "placa")}.` };
});

export const marcarPagado = accion(async (f, rpc) => {
  const personas = f.getAll("persona");
  if (personas.length === 0) throw new Invalida("Marca al menos un socio.");
  const n = await rpc("marcar_requisito_previo", { p_personas: personas, p_gestion: Number(dato(f, "gestion")), p_requisito: dato(f, "requisito"), p_motivo: dato(f, "motivo") });
  return { ok: n === 1 ? "1 socio marcado como pagado." : `${n} socios marcados como pagados.` };
});

export const anularMarca = accion(async (f, rpc) => {
  await rpc("anular_requisito_previo", { p_id: dato(f, "id"), p_motivo: dato(f, "motivo") });
  return { ok: "Marca anulada." };
});
