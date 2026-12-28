"use server";

import { revalidatePath } from "next/cache";
import { leerApertura, MAX_BYTES } from "@/lib/apertura-csv";
import { esSesion, fallaDeRpc } from "@/lib/envio-servidor";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { ESCRIBE, escribe, LECTURA } from "@/lib/menu";
import { validarMotivo } from "@/lib/obligaciones-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { tasaDelDia } from "@/lib/tasa";
import type { RespuestaConsulta, RespuestaDoc } from "../../cuentas/acciones";

// Cada acción se autoriza sola (el proxy no cubre las Server Actions). El archivo se lee aquí; las reglas de cada fila las decide la base.

// revision: la huella de lo que la persona vio y confirmó; viaja en los reintentos con la misma clave.
export type EntradaApertura = { fecha: string; puente: string; archivo: string; csv: string; revision: string };
export type Carga = { id: string; fecha: string; creado: string; filas: number; debe: number; haber: number; usuario: string | null; anulada: { fecha: string; motivo: string } | null };
export type EstadoApertura = { hoy: string; plan: boolean; puente: string | null; queda: number | null; puentes: { codigo: string; nombre: string }[]; cargas: Carga[] };
export type Avisos = {
  cajas: { codigo: string; nombre: string; moneda: "BOB" | "USD"; saldo: number; resultante: number }[];
  cuentas: { codigo: string; nombre: string }[];
};
export type Revision = { errores: string[]; filas: number; debe: number; haber: number; queda: number; avisos: Avisos; revision: string | null; por_tipo: { tipo: string; lado: "debe" | "haber"; filas: number; bs: number; usd: number }[] };
// Lo que responde la base, con los nombres que usa el envío compartido (use-envio.tsx).
export type DocApertura = Carga & { movimiento_id: string; operacion_id: null; serie: null; numero: null; asiento_numero: null; importe: number; anulado: boolean };
type ErrorDeFila = { fila: number | null; mensaje: string };

const doc = (c: Carga): DocApertura => ({ ...c, movimiento_id: c.id, operacion_id: null, serie: null, numero: null, asiento_numero: null, importe: c.debe, anulado: !!c.anulada });
const textos = (e: ErrorDeFila[]) => e.map((x) => (x.fila === null ? x.mensaje : `Fila ${x.fila}: ${x.mensaje}`));
const SIN_ACCESO = "Tu sesión terminó o tu cuenta ya no tiene acceso.";

async function rol() {
  const ctx = await obtenerContexto();
  return ctx.tipo === "ok" ? ctx.rol : null;
}
const autorizado = async (roles = ESCRIBE) => roles.includes((await rol()) ?? "AUX"); // sin sesión cuenta como sin permiso

function preparar(e: EntradaApertura): { ok: true; datos: object } | { ok: false; campo: string; errores: string[] } {
  const mal = (campo: string, ...errores: string[]) => ({ ok: false as const, campo, errores });
  if (typeof e?.fecha !== "string" || !fechaReal(e.fecha) || e.fecha > hoyIso()) return mal("fecha", "Elige una fecha de hoy o anterior.");
  if (typeof e.puente !== "string" || !e.puente || e.puente.length > 20) return mal("puente", "Elige la cuenta puente.");
  if (typeof e.csv !== "string" || !e.csv) return mal("archivo", "Elige el archivo.");
  if (Buffer.byteLength(e.csv) > MAX_BYTES) return mal("archivo", `El archivo pesa más de ${MAX_BYTES / 1024} KB. Divídelo en partes.`);
  const l = leerApertura(e.csv);
  if (l.errores.length) return mal("archivo", ...l.errores);
  return { ok: true, datos: { fecha: e.fecha, puente: e.puente, filas: l.filas } };
}

export async function revisarApertura(entrada: EntradaApertura): Promise<{ ok: true; revision: Revision } | { ok: false; error: string }> {
  if (!(await autorizado())) return { ok: false, error: SIN_ACCESO };
  const v = preparar(entrada);
  if (!v.ok) return { ok: true, revision: { errores: v.errores, filas: 0, debe: 0, haber: 0, queda: 0, avisos: { cajas: [], cuentas: [] }, revision: null, por_tipo: [] } };
  await tasaDelDia(await crearCliente(), entrada.fecha); // los saldos en dólares usan la tasa de la fecha de la apertura
  const { data, error } = await (await crearCliente()).rpc("revisar_apertura", { p_datos: v.datos });
  if (error) {
    const f = fallaDeRpc("revisar_apertura", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? SIN_ACCESO : "No se pudo revisar el archivo. Vuelve a intentarlo.") };
  }
  const r = data as Omit<Revision, "errores"> & { errores: ErrorDeFila[] };
  return { ok: true, revision: { ...r, errores: textos(r.errores) } };
}

export async function registrarApertura(clave: string, entrada: EntradaApertura): Promise<RespuestaDoc<DocApertura>> {
  const r = await rol();
  if (!r || !escribe(r)) return { ok: false, motivo: r ? "permiso" : "sesion", mensaje: r ? "Tu cuenta ya no tiene permiso para registrar saldos." : undefined };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "entrada", mensaje: "Recarga la página e intenta de nuevo." };
  const v = preparar(entrada);
  if (!v.ok) return { ok: false, motivo: "entrada", mensaje: v.errores[0], campo: v.campo };
  await tasaDelDia(await crearCliente(), entrada.fecha);
  const { data, error } = await (await crearCliente()).rpc("registrar_apertura", { p_clave: clave, p_datos: v.datos, p_revision: String(entrada.revision) });
  if (error) return fallaDeRpc("registrar_apertura", error);
  const errores = (data as { errores?: ErrorDeFila[] }).errores;
  if (errores) return { ok: false, motivo: "negocio", mensaje: `No se registró nada. ${textos(errores)[0]}${errores.length > 1 ? ` (y ${errores.length - 1} más: revisa el archivo).` : ""}` };
  revalidatePath("/contabilidad", "layout");
  return { ok: true, doc: doc(data as Carga) };
}

// «¿Quedó registrado el envío con esta clave?»: el servidor espera si sigue en curso. doc null = no se registró.
export async function consultarApertura(clave: string): Promise<RespuestaConsulta<DocApertura>> {
  if (!(await autorizado())) return { ok: false, motivo: "sesion" };
  if (typeof clave !== "string" || !UUID.test(clave)) return { ok: false, motivo: "servicio" };
  const { data, error } = await (await crearCliente()).rpc("apertura_por_clave", { p_clave: clave });
  if (error) {
    const c = error.code ?? "";
    if (esSesion(c, error.message)) return { ok: false, motivo: "sesion" };
    console.error(`apertura_por_clave: ${c} ${error.message}`);
    return { ok: false, motivo: "servicio" };
  }
  if (data) revalidatePath("/contabilidad", "layout");
  return { ok: true, doc: data ? doc(data as Carga) : null };
}

export async function releerEstado(): Promise<{ ok: true; estado: EstadoApertura } | { ok: false }> {
  if (!(await autorizado(LECTURA))) return { ok: false };
  const { data, error } = await (await crearCliente()).rpc("apertura_estado");
  if (error) {
    console.error(`apertura_estado: ${error.code ?? ""} ${error.message}`);
    return { ok: false };
  }
  return { ok: true, estado: data as EstadoApertura };
}

export async function anularApertura(id: string, motivo: string): Promise<{ ok: true } | { ok: false; error: string }> {
  if (!(await autorizado())) return { ok: false, error: SIN_ACCESO };
  const m = validarMotivo(motivo);
  if (!m.ok) return { ok: false, error: m.error };
  if (typeof id !== "string" || !UUID.test(id)) return { ok: false, error: "Recarga la página e intenta de nuevo." };
  const { error } = await (await crearCliente()).rpc("anular_apertura", { p_id: id, p_motivo: m.v });
  if (error) {
    const f = fallaDeRpc("anular_apertura", error);
    return { ok: false, error: f.mensaje ?? (f.motivo === "sesion" ? SIN_ACCESO : "No se pudo anular. Recarga la página y revisa antes de repetirlo.") };
  }
  revalidatePath("/contabilidad", "layout");
  return { ok: true };
}
