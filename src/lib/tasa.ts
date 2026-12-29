// La tasa contable de una fecha (hoy por defecto) para las pantallas. Si nadie la registró, registra la oficial del BCB y vuelve a leer:
// ninguna pantalla depende de que otra haya cargado antes. Si no se pudo, vale la última registrada antes (como app.tc_del_dia) y `de` dice de
// qué día es. Solo de servidor. Nunca lanza.
import type { SupabaseClient } from "@supabase/supabase-js";
import { evidenciaBcb, tasaOficial } from "./bcb.ts";

const reales = {
  oficial: tasaOficial,
  // Se carga solo al registrar: el módulo de la clave es server-only y las pruebas lo reemplazan.
  registrar: async (org: string, fecha: string, valor: number, evidencia: string) =>
    (await import("@/lib/supabase/admin")).registrarTasaBcb(org, fecha, valor, evidencia),
};

// Lo que la pantalla sabe de la tasa. `de`: la que rige no es la del día pedido sino la de esa fecha.
export type TasaDia = { fecha: string; valor: number | null; de?: string; ultima: { fecha: string; valor: number } | null };

export async function tasaDelDia(supabase: SupabaseClient, fecha?: string, de = reales) {
  const r = await delDia(supabase, fecha, de);
  const dia = r.data as { valor: number | null; ultima?: { fecha: string; valor: number; fuente: string } | null } | null;
  return dia && dia.valor === null && dia.ultima ? { ...r, data: { ...dia, valor: dia.ultima.valor, fuente: dia.ultima.fuente, de: dia.ultima.fecha } } : r;
}

async function delDia(supabase: SupabaseClient, fecha: string | undefined, de: typeof reales) {
  const leer = () => supabase.rpc("tipo_cambio_del_dia", fecha ? { p_fecha: fecha } : {});
  const r = await leer(); // la base exige el rol: sin él no se registra nada
  const dia = r.data as { fecha: string; valor: number | null } | null;
  if (r.error || !dia || dia.valor !== null) return r;
  try {
    const valor = await de.oficial(dia.fecha);
    if (valor === null) return r;
    const yo = await supabase.rpc("mi_contexto"); // la organización sale de la sesión que verifica la base, nunca del navegador
    const org = (yo.data as { org_id: string }[] | null)?.[0]?.org_id;
    if (!org) return r;
    await de.registrar(org, dia.fecha, valor, evidenciaBcb(dia.fecha, valor));
    const otra = await leer();
    return otra.error ? r : otra;
  } catch (e) {
    console.error(`[tasa] ${e instanceof Error ? e.message : e}`);
    return r;
  }
}
