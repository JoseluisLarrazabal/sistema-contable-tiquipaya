"use server";

import { crearCliente } from "@/lib/supabase/server";
import type { Fila } from "@/lib/buscar";
import { aCentavos } from "@/lib/dinero";
import type { Semana } from "@/lib/semanas";
import { entradaCobroValida } from "@/lib/cobro-entrada";
import type { ReciboImpreso } from "@/lib/impresion";

export type Respuesta = { ok: true; filas: Fila[] } | { ok: false; motivo: "corto" | "sesion" | "servicio" };

// La autorización la hace buscar_socios (exigir_rol con el JWT de las cookies); aquí solo se traduce el error.
export async function buscarSocios(texto: string): Promise<Respuesta> {
  const t = String(texto ?? "").trim().slice(0, 100);
  if (t.length < 3) return { ok: false, motivo: "corto" };
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("buscar_socios", { p_texto: t });
  if (error) return { ok: false, motivo: error.code === "42501" || error.code?.startsWith("PGRST30") ? "sesion" : "servicio" };
  return { ok: true, filas: data as Fila[] };
}

const esSesion = (c?: string) => c === "42501" || !!c?.startsWith("PGRST30");
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type DatosSemanas = { semanas: Semana[]; precio: number | null }; // precio en centavos; null si no hay tarifa
export type RespuestaSemanas = { ok: true; datos: DatosSemanas } | { ok: false; motivo: "sesion" | "servicio" };

export async function semanasDeVehiculo(vehiculo: string): Promise<RespuestaSemanas> {
  if (!UUID.test(vehiculo)) return { ok: false, motivo: "servicio" };
  const supabase = await crearCliente();
  const [s, c] = await Promise.all([
    supabase.rpc("semanas_vehiculo", { p_vehiculo: vehiculo }),
    supabase.from("v_conceptos").select("precio_vigente").eq("uso", "hoja").maybeSingle(),
  ]);
  const err = s.error ?? c.error;
  if (err) return { ok: false, motivo: esSesion(err.code) ? "sesion" : "servicio" };
  const p = (c.data as { precio_vigente: number | string | null } | null)?.precio_vigente;
  return { ok: true, datos: { semanas: s.data as Semana[], precio: p == null ? null : aCentavos(Number(p)) } };
}

export type Recibo = { operacion_id: string; serie: string; numero: number; uso: "hoja" | "ahorro"; gestion: number | null; semana: number | null; importe: number };
export type Cobro = { grupo: string; total: number; recibos: Recibo[] };
export type RespuestaCobro = { ok: true; cobro: Cobro } | { ok: false; motivo: "sesion" | "permiso" | "negocio" | "entrada" | "servicio"; mensaje?: string };

// p_total_esperado hace que el servidor rechace el cobro si el precio cambió desde que el cajero lo vio.
export async function cobrarHojas(clave: string, vehiculo: string, lunes: string[], ahorro: number | null, totalEsperado: number): Promise<RespuestaCobro> {
  if (!UUID.test(clave) || !UUID.test(vehiculo) || !entradaCobroValida(lunes, ahorro, totalEsperado)) return { ok: false, motivo: "entrada" }; // rechazada antes de llamar a la BD: nunca se registró
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("cobrar_hojas", {
    p_clave: clave, p_vehiculo: vehiculo, p_lunes: lunes, p_ahorro: ahorro, p_total_esperado: totalEsperado,
  });
  if (error) {
    if (error.code === "P0001" || error.code === "P0002") return { ok: false, motivo: "negocio", mensaje: error.message };
    if (error.code === "42501" && /tu rol no está habilitado/.test(error.message)) return { ok: false, motivo: "permiso" };
    if (esSesion(error.code)) return { ok: false, motivo: "sesion" };
    return { ok: false, motivo: "servicio" };
  }
  return { ok: true, cobro: data as Cobro };
}

export type Reciente = { grupo: string; hora: string; placa: string | null; titular: string | null; recibos: string[]; total: number; anulado: boolean; parcial: boolean };
export type RespuestaRecientes = { ok: true; filas: Reciente[] } | { ok: false };

export async function ultimosCobros(): Promise<RespuestaRecientes> {
  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ultimos_cobros", { p_limite: 10 });
  return error ? { ok: false } : { ok: true, filas: data as Reciente[] };
}

export type RespuestaImpresion = { ok: true; recibos: ReciboImpreso[] } | { ok: false; motivo: "sesion" | "negocio" | "servicio"; mensaje?: string };

// Imprime recibos por id de operación, o todos los de un cobro (grupo). Cada llamada queda registrada: la repetida sale como COPIA.
export async function imprimirRecibos(destino: { operaciones: string[] } | { grupo: string }): Promise<RespuestaImpresion> {
  const supabase = await crearCliente();
  let ids: string[];
  if ("grupo" in destino) {
    if (!UUID.test(destino.grupo)) return { ok: false, motivo: "servicio" };
    const g = await supabase.rpc("recibos_de_grupo", { p_grupo: destino.grupo });
    if (g.error) return fallaImpresion(g.error);
    ids = g.data as string[];
  } else {
    ids = destino.operaciones;
    if (!Array.isArray(ids) || ids.length < 1 || ids.length > 60 || ids.some((i) => !UUID.test(i))) return { ok: false, motivo: "servicio" };
  }
  const { data, error } = await supabase.rpc("imprimir_recibos", { p_operaciones: ids });
  return error ? fallaImpresion(error) : { ok: true, recibos: data as ReciboImpreso[] };
}

function fallaImpresion(e: { code?: string; message: string }): RespuestaImpresion {
  if (e.code === "P0001") return { ok: false, motivo: "negocio", mensaje: e.message };
  if (esSesion(e.code)) return { ok: false, motivo: "sesion" };
  return { ok: false, motivo: "servicio" };
}
