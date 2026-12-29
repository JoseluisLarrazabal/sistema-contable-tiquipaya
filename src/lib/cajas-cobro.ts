import type { SupabaseClient } from "@supabase/supabase-js";
import { UUID } from "./socios-entrada.ts";
import type { Moneda } from "./tesoreria-entrada.ts";

// Las cajas en las que cobra quien usa la pantalla (con el talonario, quien cobró el papel): public.cajas_cobro. Otros ingresos y Vender piden además
// los bancos (public.bancos_cobro).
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

// «Caja o banco»: las cajas de ingresos y los bancos. soloBs: un precio fijo solo se cobra en bolivianos.
export const destinosDe = (cajas: CajaCobro[] | null | undefined, soloBs = false) =>
  (cajas ?? []).filter((c) => c.tipo !== "ahorro" && (!soloBs || c.moneda === "BOB"));

// Sin elegir nada, la caja habitual en Bs: un banco o los dólares se eligen a mano. Lo elegido que ya no está en la lista no se cambia por otra cosa:
// "" obliga a elegir. Sin lista (no se leyó) viaja lo elegido y decide la base.
export const destinoElegido = (cajas: CajaCobro[] | null | undefined, soloBs: boolean, elegida = "") => {
  if (!elegida) return cajaElegida(cajas, "ingresos", "BOB");
  return !cajas || destinosDe(cajas, soloBs).some((c) => c.codigo === elegida) ? elegida : "";
};

export const esBanco = (cajas: CajaCobro[] | null | undefined, codigo: string) => !!cajas?.some((c) => c.codigo === codigo && c.tipo === "banco");

// Lo que falta antes de enviar; la base lo vuelve a comprobar. Sin lista no se exige nada: la base usa la habitual o dice que no hay.
export function faltaEnDestino(cajas: CajaCobro[] | null | undefined, soloBs: boolean, caja: string, respaldo: string): { campo: "caja" | "respaldo"; texto: string } | null {
  if (!caja) return destinosDe(cajas, soloBs).length ? { campo: "caja", texto: "Elige la caja o el banco." } : null;
  return esBanco(cajas, caja) && !/[0-9]/.test(respaldo) ? { campo: "respaldo", texto: "Escribe el número de boleta o de operación del banco." } : null;
}

// Se lee junto con los datos de cada pantalla. null: no se pudo (la pantalla lo dice y la base usa la habitual). `usuario`: quien cobró el papel del talonario.
// conBancos: solo Otros ingresos y Vender, y nunca con el talonario (el papel es efectivo).
export async function leerCajas(supabase: SupabaseClient, usuario?: string | null, conBancos = false): Promise<CajaCobro[] | null> {
  if (usuario && !UUID.test(usuario)) return null;
  const [cajas, bancos] = await Promise.all([
    supabase.rpc("cajas_cobro", usuario ? { p_usuario: usuario } : {}),
    conBancos ? supabase.rpc("bancos_cobro") : null,
  ]);
  for (const [rpc, error] of [["cajas_cobro", cajas.error], ["bancos_cobro", bancos?.error]] as const)
    if (error && error.code !== "42501") console.error(`${rpc}: ${error.code ?? ""} ${error.message}`); // 42501: un rol que no cobra
  // Una lista sin los bancos por una falla haría desaparecer el elegido: null conserva la última buena.
  if (cajas.error || (bancos?.error && bancos.error.code !== "42501")) return null;
  return [...(cajas.data as CajaCobro[]), ...((bancos?.data ?? []) as CajaCobro[])];
}

// En los datos que viajan a la base, que es quien comprueba la caja.
export const conCaja = (caja: unknown): { caja?: string } => (typeof caja === "string" && caja ? { caja: caja.slice(0, 40) } : {});
