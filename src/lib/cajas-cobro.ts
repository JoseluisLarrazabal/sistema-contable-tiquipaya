import type { SupabaseClient } from "@supabase/supabase-js";
import { UUID } from "./socios-entrada.ts";
import type { Moneda } from "./tesoreria-entrada.ts";

// Las cajas en las que cobra quien usa la pantalla (con el talonario, quien cobró el papel): public.cajas_cobro.
export type CajaCobro = { codigo: string; nombre: string; tipo: "ingresos" | "ahorro" | "banco"; moneda: Moneda; habitual: boolean };

export const cajasDe = (cajas: CajaCobro[] | null | undefined, tipo: CajaCobro["tipo"], moneda: string) =>
  (cajas ?? []).filter((c) => c.tipo === tipo && c.moneda === moneda);

// La que se envía: la elegida si sigue siendo suya; si no, la habitual. "" sin lista: no se envía y la base usa la habitual.
export function cajaElegida(cajas: CajaCobro[] | null | undefined, tipo: CajaCobro["tipo"], moneda: string, elegida = ""): string {
  const suyas = cajasDe(cajas, tipo, moneda);
  return (suyas.find((c) => c.codigo === elegida) ?? suyas.find((c) => c.habitual) ?? suyas[0])?.codigo ?? "";
}

// Con el envío ya salido: lo que se envió, esté o no en la lista. null: no se envió caja y la puso la base; aquí no se adivina cuál.
export const nombreEnviado = (cajas: CajaCobro[] | null | undefined, valor: string) => (valor ? (cajas?.find((c) => c.codigo === valor)?.nombre ?? valor) : null);

// Se lee junto con los datos de cada pantalla. null: no se pudo (la pantalla lo dice y la base usa la habitual). `usuario`: quien cobró el papel del talonario.
export async function leerCajas(supabase: SupabaseClient, usuario?: string | null): Promise<CajaCobro[] | null> {
  if (usuario && !UUID.test(usuario)) return null;
  const { data, error } = await supabase.rpc("cajas_cobro", usuario ? { p_usuario: usuario } : {});
  let base: CajaCobro[] = [];
  if (!error) base = (data as CajaCobro[]) ?? [];
  else if (error.code !== "42501") console.error(`cajas_cobro: ${error.code ?? ""} ${error.message}`); // 42501: un rol que no cobra
  // Asegura que las 6 cajas del Resumen aparezcan en todos los combos, incluyendo bancos.
  const { data: todas } = await supabase.from("v_cajas_catalogo").select("codigo,nombre,tipo,moneda");
  const codigos = new Set(base.map((c) => c.codigo));
  for (const c of (todas ?? []) as { codigo: string; nombre: string; tipo: string; moneda: string }[]) {
    if (!codigos.has(c.codigo)) base.push({ codigo: c.codigo, nombre: c.nombre, tipo: c.tipo as CajaCobro["tipo"], moneda: c.moneda as Moneda, habitual: false });
  }
  return base.length ? base : null;
}

// En los datos que viajan a la base, que es quien comprueba la caja.
export const conCaja = (caja: unknown): { caja?: string } => (typeof caja === "string" && caja ? { caja: caja.slice(0, 40) } : {});
