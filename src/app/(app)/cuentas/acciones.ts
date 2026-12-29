"use server";

import { revalidatePath } from "next/cache";
import { crearCliente } from "@/lib/supabase/server";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearAccion } from "@/lib/accion";
import { esSesion, fallaDeRpc, type MotivoFalla } from "@/lib/envio-servidor";
import { hoyIso } from "@/lib/fechas";
import { esFechaReal } from "@/lib/cobro-entrada";
import { texto, tipoPersona, UUID } from "@/lib/socios-entrada";
import { CASOS, esCaso, validarDeuda, validarMotivo, validarPago, validarReclas, validarRendicion, type EntradaDeuda, type EntradaPago, type EntradaReclas, type EntradaRendicion } from "@/lib/obligaciones-entrada";
import { leerCatalogos, leerFicha, type Catalogos, type LecturaFicha, type Moneda } from "./datos";

// Cada acción se autoriza sola (el proxy no cubre las Server Actions) y valida la entrada; las reglas de negocio las decide la base.

// La respuesta de app.obl_respuesta.
export type Doc = {
  obligacion_id: string; codigo: string; movimiento_id: string; clase: "origen" | "aplicacion"; importe: number; moneda: Moneda;
  operacion_id: string | null; serie: string | null; numero: number | null; asiento_id: string | null; asiento_numero: number | null; anulado: boolean;
};
export type RespuestaDoc<D = Doc> = { ok: true; doc: D } | { ok: false; motivo: MotivoFalla; mensaje?: string; campo?: string };
export type RespuestaConsulta<D = Doc> = { ok: true; doc: D | null } | { ok: false; motivo: "sesion" | "servicio" };

async function rol() {
  const ctx = await obtenerContexto();
  return ctx.tipo === "ok" ? ctx.rol : null;
}

type Valida = { ok: true; rpc: string; datos: Record<string, unknown> } | { ok: false; campo: string; error: string };

// Registrar es de Contabilidad. La clave la conserva la pantalla: repetirla devuelve lo ya registrado, sin duplicar.
async function registrar(clave: string, v: Valida): Promise<RespuestaDoc> {
  const r = await rol();
  if (r !== "CON") return { ok: false, motivo: r ? "permiso" : "sesion", mensaje: r ? "Solo Contabilidad registra deudas, cobros y pagos." : undefined };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.error, campo: v.campo };
  const { data, error } = await (await crearCliente()).rpc(v.rpc, { p_clave: clave, p_datos: v.datos });
  if (error) return fallaDeRpc(v.rpc, error);
  revalidatePath("/cuentas", "layout");
  return { ok: true, doc: data as Doc };
}

export async function registrarDeuda(clave: string, entrada: EntradaDeuda): Promise<RespuestaDoc> {
  const v = validarDeuda(entrada, hoyIso());
  return registrar(clave, v.ok ? { ok: true, rpc: v.efectivo ? "crear_obligacion_efectivo" : "crear_obligacion_sin_efectivo", datos: v.datos } : v);
}
export async function registrarPago(clave: string, entrada: EntradaPago): Promise<RespuestaDoc> {
  const v = validarPago(entrada);
  return registrar(clave, v.ok ? { ok: true, rpc: "cobrar_pagar_obligacion", datos: v.datos } : v);
}
export async function registrarRendicion(clave: string, entrada: EntradaRendicion): Promise<RespuestaDoc> {
  const v = validarRendicion(entrada);
  return registrar(clave, v.ok ? { ok: true, rpc: "rendir_condonar_obligacion", datos: v.datos } : v);
}

export async function registrarReclas(clave: string, entrada: EntradaReclas): Promise<RespuestaDoc> {
  const v = validarReclas(entrada);
  return registrar(clave, v.ok ? { ok: true, rpc: "reclasificar_obligacion", datos: v.datos } : v);
}

// «¿Quedó registrado el envío con esta clave?»: el servidor espera si sigue en curso. doc null = no se registró.
async function consultar(clase: "deuda" | "deuda-sin" | "pago" | "rend" | "reclas", clave: string): Promise<RespuestaConsulta> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false, motivo: "sesion" };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("obligacion_por_clave", { p_clase: clase, p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c)) return { ok: false, motivo: "sesion" };
    console.error(`obligacion_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  if (data) revalidatePath("/cuentas", "layout");
  return { ok: true, doc: data ? (data as Doc) : null };
}
export async function consultarDeuda(clave: string, entrada: EntradaDeuda): Promise<RespuestaConsulta> {
  if (!esCaso(entrada?.caso)) return { ok: false, motivo: "servicio" };
  return consultar(CASOS[entrada.caso].efectivo ? "deuda" : "deuda-sin", clave);
}
export async function consultarPago(clave: string): Promise<RespuestaConsulta> {
  return consultar("pago", clave);
}
export async function consultarRendicion(clave: string): Promise<RespuestaConsulta> {
  return consultar("rend", clave);
}

export async function consultarReclas(clave: string): Promise<RespuestaConsulta> {
  return consultar("reclas", clave);
}

// Alta rápida de un tercero sin salir de «Nueva por pagar»: la misma RPC de Socios, marcado como proveedor.
const tercero = crearAccion("cuentas", "/socios", "CON");
export async function registrarTercero(f: FormData) {
  return tercero(async (datos, rpc) => {
    const id = await rpc("guardar_persona", {
      p_id: null, p_codigo: null, p_nombre: texto(datos, "nombre", "Nombre", 120, true), p_documento: texto(datos, "documento", "Documento", 30) ?? "",
      p_tipo: tipoPersona(datos, "tipo"), p_es_proveedor: true,
    }) as string;
    // El código lo pone la base. Si no se puede leer, la persona ya quedó registrada: se elige igual.
    const { data } = await (await crearCliente()).from("v_personas").select("codigo,nombre").eq("id", id).maybeSingle();
    return { ok: "Tercero registrado.", valor: JSON.stringify({ id, codigo: data?.codigo ?? "", nombre: data?.nombre ?? String(datos.get("nombre")) }) };
  })(f);
}

export async function catalogos(): Promise<{ ok: true; catalogos: Catalogos } | { ok: false }> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false };
  try {
    return { ok: true, catalogos: await leerCatalogos() };
  } catch (e) {
    console.error("catalogos de cuentas:", e);
    return { ok: false };
  }
}

// cambio: se anuló un recibo con la ventana compartida, que no refresca /cuentas; sin esto «Atrás» muestra la lista con el saldo anterior.
export async function releerFicha(id: string, cambio = false): Promise<{ ok: true; lectura: LecturaFicha } | { ok: false }> {
  const r = await rol();
  if (!r || !LECTURA.includes(r) || typeof id !== "string" || !UUID.test(id)) return { ok: false };
  if (cambio === true) revalidatePath("/cuentas", "layout");
  try {
    const lectura = await leerFicha(await crearCliente(), id);
    return lectura ? { ok: true, lectura } : { ok: false };
  } catch (e) {
    console.error("ficha de deuda:", e);
    return { ok: false };
  }
}

// Anula el asiento sin caja de una deuda (origen sin efectivo o rendición).
export async function anularAsiento(asiento: string, motivo: string): Promise<{ ok: true } | { ok: false; error: string }> {
  const r = await rol();
  if (r !== "CON" && r !== "ADM") return { ok: false, error: "Tu sesión terminó o tu cuenta ya no tiene acceso." };
  const m = validarMotivo(motivo);
  if (!m.ok) return { ok: false, error: m.error };
  if (typeof asiento !== "string" || !UUID.test(asiento)) return { ok: false, error: "Recarga la página e intenta de nuevo." };
  const { error } = await (await crearCliente()).rpc("anular_asiento_obligacion", { p_asiento_id: asiento, p_motivo: m.v });
  if (error) {
    const f = fallaDeRpc("anular_asiento_obligacion", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : "No se pudo anular. Recarga la página y revisa antes de repetirlo.") };
  }
  revalidatePath("/cuentas", "layout");
  return { ok: true };
}

// ---------------------------------------------------------------- deudas de hojas
export type PedidoHojas = { clave: string; vehiculo: string; importe: number };
export type ResultadoHojas = { vehiculo: string } & ({ ok: true; codigo: string } | { ok: false; mensaje: string });

// Una tanda: una deuda por vehículo, cada una en su propia transacción. Lo que falla en uno no detiene a los demás.
export async function reconocerDeudasHojas(gestion: number, fecha: string, pedidos: PedidoHojas[]): Promise<{ ok: true; resultados: ResultadoHojas[] } | { ok: false; motivo: MotivoFalla; mensaje?: string }> {
  const r = await rol();
  if (r !== "CON") return { ok: false, motivo: r ? "permiso" : "sesion", mensaje: r ? "Solo Contabilidad registra las deudas de hojas." : undefined };
  const valido = Number.isInteger(gestion) && esFechaReal(fecha) && Array.isArray(pedidos) && pedidos.length > 0 && pedidos.length <= 20
    && pedidos.every((p) => UUID.test(p?.clave) && UUID.test(p?.vehiculo) && Number.isFinite(p?.importe) && p.importe > 0);
  if (!valido) return { ok: false, motivo: "entrada", mensaje: "Revisa la fecha y recarga la página." };
  const supabase = await crearCliente();
  const resultados: ResultadoHojas[] = [];
  for (const p of pedidos) {
    const { data, error } = await supabase.rpc("reconocer_deuda_hojas", { p_clave: p.clave, p_vehiculo: p.vehiculo, p_gestion: gestion, p_fecha: fecha, p_importe_esperado: p.importe });
    if (!error) {
      resultados.push({ vehiculo: p.vehiculo, ok: true, codigo: (data as Doc).codigo });
      continue;
    }
    const f = fallaDeRpc("reconocer_deuda_hojas", error);
    if (f.motivo === "sesion" || f.motivo === "permiso") return { ok: false, motivo: f.motivo, mensaje: f.mensaje };
    resultados.push({ vehiculo: p.vehiculo, ok: false, mensaje: f.mensaje ?? "No se pudo confirmar si se registró: recarga la página." });
  }
  return { ok: true, resultados };
}

// Se revalida una sola vez al final de la lista: recalcular las propuestas después de cada tanda costaría de más.
export async function actualizarDeudasHojas() {
  if (await rol()) revalidatePath("/cuentas", "layout");
}
