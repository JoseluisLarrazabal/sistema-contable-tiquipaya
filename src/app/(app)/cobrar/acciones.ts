"use server";

import { crearCliente } from "@/lib/supabase/server";
import { UUID } from "@/lib/socios-entrada";
import { envioCobroValido, llamadaDeCobro, type EnvioCobro } from "@/lib/cobro-entrada";
import { leerDatosCobro, type DatosCobro } from "@/lib/cobro-vehiculo";
import { leerTodas } from "@/lib/cobro-envio";
import type { ReciboImpreso } from "@/lib/impresion";
import { motivoDeRpc } from "@/lib/envio-servidor";
import { conPapel, papelValido, type Papel } from "@/lib/contingencia";
import { leerCajas, type CajaCobro } from "@/lib/cajas-cobro";

export type RespuestaCobroVehiculo = { ok: true; datos: DatosCobro; cajas: CajaCobro[] | null } | { ok: false; motivo: "sesion" | "permiso" | "servicio" };

// Todo lo que la ventanilla necesita del vehículo en una llamada: qué se cobra, el precio, las semanas, la nivelación y el motivo si no se puede cobrar.
export async function cobroDeVehiculo(vehiculo: string, papel?: Papel | null): Promise<RespuestaCobroVehiculo> {
  if (!UUID.test(vehiculo) || !papelValido(papel)) return { ok: false, motivo: "servicio" };
  const supabase = await crearCliente();
  const [{ data, error }, cajas] = await Promise.all([
    papel ? supabase.rpc("contingencia_vehiculo", { p_fecha: papel.fecha, p_vehiculo: vehiculo }) : supabase.rpc("cobro_vehiculo", { p_vehiculo: vehiculo }),
    leerCajas(supabase, papel?.usuario),
  ]);
  if (error) return { ok: false, motivo: motivoDeRpc(error) };
  return { ok: true, datos: leerDatosCobro(data as Record<string, unknown>), cajas };
}

export type Recibo = {
  operacion_id: string; serie: string; numero: number; uso: "hoja" | "atrasadas" | "ahorro" | "nivelacion" | "frecuencia_semanal" | "frecuencia_anual" | "derecho_trabajo"; // atrasadas: semanas pasadas de hoja de ruta, sin hoja
  gestion: number | null; semana: number | null; cantidad: number; importe: number; anulado: boolean;
  semanas: { gestion: number; semana: number }[] | null; unidad: "hojas" | "semanas"; // un recibo de frecuencia puede pagar varias semanas
};
export type Cobro = { grupo: string; total: number; recibos: Recibo[] };
export type RespuestaCobro = { ok: true; cobro: Cobro } | { ok: false; motivo: "sesion" | "permiso" | "negocio" | "entrada" | "servicio"; mensaje?: string };

// total esperado: el servidor rechaza el cobro si el precio cambió desde que el cajero lo vio. La misma clave con los mismos datos devuelve los mismos recibos.
export async function cobrar(clave: string, vehiculo: string, envio: EnvioCobro, papel?: Papel | null): Promise<RespuestaCobro> {
  if (!UUID.test(clave) || !UUID.test(vehiculo) || !envioCobroValido(envio) || !papelValido(papel)) return { ok: false, motivo: "entrada" }; // rechazada antes de llamar a la BD: nunca se registró
  const supabase = await crearCliente();
  const [rpc, args] = conPapel(...llamadaDeCobro(clave, vehiculo, envio), papel);
  const { data, error } = await supabase.rpc(rpc, args);
  if (error) {
    if (error.code === "P0001" || error.code === "P0002") return { ok: false, motivo: "negocio", mensaje: error.message.charAt(0).toUpperCase() + error.message.slice(1) };
    return { ok: false, motivo: motivoDeRpc(error) };
  }
  return { ok: true, cobro: data as Cobro };
}

export type Pendiente = { vehiculo_id: string; codigo: string; placa: string | null; titular: string | null; gestion: number; semana: number; debe: number };
export type RespuestaPendientes = { ok: true; filas: Pendiente[] } | { ok: false; motivo: "sesion" | "permiso" | "servicio" };

// Radiomóviles y camionetas con semanas sin pagar de la gestión en curso (solo informa: no cobra).
export async function frecuenciasPendientes(): Promise<RespuestaPendientes> {
  const supabase = await crearCliente();
  let falla: { code?: string; message: string } | null = null;
  // PostgREST corta cada respuesta en max_rows (1000): se lee por páginas para no entregar una lista cortada sin avisar.
  const filas = await leerTodas<Pendiente>(async (desde, hasta) => {
    const { data, error } = await supabase.rpc("frecuencias_pendientes").range(desde, hasta);
    if (error) { falla = error; return null; }
    return data as Pendiente[];
  });
  if (!filas) return { ok: false, motivo: falla ? motivoDeRpc(falla) : "servicio" };
  return { ok: true, filas };
}

export type Reciente = { grupo: string; hora: string; placa: string | null; titular: string | null; recibos: string[]; total: number; anulado: boolean; parcial: boolean; con_hoja: boolean };
export type RespuestaRecientes = { ok: true; filas: Reciente[]; conHoja: boolean } | { ok: false }; // conHoja: el interruptor «Imprimir la hoja de ruta»

export async function ultimosCobros(): Promise<RespuestaRecientes> {
  const supabase = await crearCliente();
  const [{ data, error }, ajuste] = await Promise.all([supabase.rpc("ultimos_cobros", { p_limite: 10 }), supabase.from("v_ajustes").select("imprimir_hoja_ruta").maybeSingle()]);
  // Sin leer el ajuste se ofrece la hoja: la base la rechaza si está apagada.
  return error ? { ok: false } : { ok: true, filas: data as Reciente[], conHoja: (ajuste.data?.imprimir_hoja_ruta as boolean | undefined) ?? true };
}

export type RespuestaImpresion = { ok: true; recibos: ReciboImpreso[] } | { ok: false; motivo: "sesion" | "negocio" | "servicio"; mensaje?: string };

// Imprime recibos por id de operación, o todos los de un cobro (grupo); con `hoja`, sus hojas de ruta. Cada llamada queda registrada
// (recibo y hoja por separado): la repetida sale como COPIA.
export async function imprimirRecibos(destino: { operaciones: string[] } | { grupo: string }, hoja = false): Promise<RespuestaImpresion> {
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
  const { data, error } = await supabase.rpc(hoja ? "imprimir_hojas" : "imprimir_recibos", { p_operaciones: ids });
  return error ? fallaImpresion(error) : { ok: true, recibos: data as ReciboImpreso[] };
}

function fallaImpresion(e: { code?: string; message: string }): RespuestaImpresion {
  if (e.code === "P0001") return { ok: false, motivo: "negocio", mensaje: e.message };
  const motivo = motivoDeRpc(e);
  return motivo === "permiso" ? { ok: false, motivo: "negocio", mensaje: "No tienes permiso para imprimir ese recibo." } : { ok: false, motivo };
}
