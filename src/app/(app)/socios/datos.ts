import { notFound } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";
import type { Linea } from "./campos";
import type { Ahorrado, Movimiento } from "../ahorros/acciones";
import { hoyIso } from "@/lib/fechas";
import { UUID } from "@/lib/socios-entrada";

export const idValido = (id: string) => (UUID.test(id) ? id : notFound());

// Lecturas por las vistas v_* (security_invoker): la RLS ya limita a ADM y CON de la organización. Un error de lectura llega a error.tsx.
export type Persona = { id: string; codigo: string; nombre: string; documento: string | null; tipo: "natural" | "juridica"; telefono: string | null; es_socio: boolean; subcuenta: number; direccion: string | null; tipo_ingreso: string | null; fecha_nacimiento: string | null };
export type Vehiculo = { id: string; codigo: string; modalidad: string; linea_id: string | null; linea_nombre: string | null; baja_fecha: string | null; placa_actual: string | null; titular_id: string | null; titular_codigo: string | null; titular_nombre: string | null; anio: number | null; nota: string | null; es_doble: boolean; nro_movil: string | null };
export type Historia = { vehiculo_id: string; tipo: "placa" | "titular"; valor: string; persona_id: string | null; vigente_desde: string; vigente_hasta: string | null };
export type HojaPrevia = { vehiculo_id: string; gestion: number; hojas: number; exento: boolean; motivo: string | null; updated_at: string };
export type Afiliacion = { id: string; linea_codigo: string; linea_nombre: string; vigente_desde: string; vigente_hasta: string | null };

function ok<T>(r: { data: T | null; error: { message: string } | null }): T | null {
  if (r.error) throw new Error(r.error.message);
  return r.data;
}

export type CodigoPlan = { cuenta_id: string; subcuenta: string; cuenta: string };

export async function lineas(): Promise<Linea[]> {
  const sb = await crearCliente();
  return ok(await sb.from("v_lineas").select("id,codigo,nombre").order("codigo")) ?? [];
}

export async function fichaPersona(id: string) {
  const sb = await crearCliente();
  const [p, a, v, l, t] = await Promise.all([
    sb.from("v_personas").select("id,codigo,nombre,documento,tipo,telefono,es_socio,subcuenta,direccion,tipo_ingreso,fecha_nacimiento").eq("id", id).maybeSingle(),
    sb.from("v_afiliaciones").select("id,linea_codigo,linea_nombre,vigente_desde,vigente_hasta").eq("persona_id", id).order("vigente_desde", { ascending: false }),
    sb.from("v_vehiculos").select("*").eq("titular_id", id).order("codigo"),
    lineas(),
    sb.from("v_historial_vehiculo").select("vehiculo_id,vigente_hasta").eq("persona_id", id).not("vigente_hasta", "is", null).order("vigente_hasta", { ascending: false }),
  ]);
  const persona = ok(p) as Persona | null;
  if (!persona) notFound();
  // El saldo va aparte del resto: si la persona no existe, la función falla en vez de responder vacío.
  const [saldo, movs] = await Promise.all([sb.rpc("ahorro_de_persona", { p_persona: id }), sb.rpc("ahorro_movimientos", { p_persona: id })]);
  const ahorrado = (ok(saldo) ?? []) as Ahorrado;
  const movimientos = (ok(movs) ?? []) as Movimiento[];
  // Los que ya no son suyos: vendidos o de baja, con la placa que tenían entonces.
  const suyos = (ok(t) ?? []) as { vehiculo_id: string; vigente_hasta: string }[];
  const placas = suyos.length ? ((ok(await sb.from("v_historial_vehiculo").select("vehiculo_id,valor,vigente_desde").eq("tipo", "placa").in("vehiculo_id", suyos.map((s) => s.vehiculo_id)).order("vigente_desde", { ascending: false })) ?? []) as Historia[]) : [];
  const anteriores = suyos.map((s) => ({ id: s.vehiculo_id, hasta: s.vigente_hasta, placa: placas.find((x) => x.vehiculo_id === s.vehiculo_id && x.vigente_desde <= s.vigente_hasta)?.valor ?? null }));
  const codigos = (ok(await sb.rpc("codigos_persona", { p_persona: id })) ?? []) as CodigoPlan[];
  return { persona, codigos, ahorrado, movimientos, afiliaciones: (ok(a) ?? []) as Afiliacion[], vehiculos: (ok(v) ?? []) as Vehiculo[], anteriores, lineas: l };
}

export async function fichaVehiculo(id: string) {
  const sb = await crearCliente();
  const [v, h, l] = await Promise.all([
    sb.from("v_vehiculos").select("*").eq("id", id).maybeSingle(),
    sb.from("v_historial_vehiculo").select("*").eq("vehiculo_id", id).order("vigente_desde", { ascending: false }),
    lineas(),
  ]);
  const vehiculo = ok(v) as Vehiculo | null;
  if (!vehiculo) notFound();
  return { vehiculo, historia: (ok(h) ?? []) as Historia[], lineas: l };
}

export async function nombrePersona(id: string): Promise<{ id: string; texto: string } | undefined> {
  const sb = await crearCliente();
  const p = ok(await sb.from("v_personas").select("id,codigo,nombre").eq("id", id).maybeSingle()) as Pick<Persona, "id" | "codigo" | "nombre"> | null;
  return p ? { id: p.id, texto: `${p.nombre} (${p.codigo})` } : undefined;
}

export type Bloqueo = { id: string; persona_id: string; persona: string; vehiculo_id: string | null; placa: string | null; motivo: string; desde: string; usuario: string | null; levantado_el: string | null; levantado_por: string | null; levantado_motivo: string | null };

// De una persona, todos los suyos; de un vehículo, los puestos a él y los que hoy lo alcanzan (vigentes primero).
export async function bloqueos(de: { p_persona: string } | { p_vehiculo: string }): Promise<Bloqueo[]> {
  const sb = await crearCliente();
  return (ok(await sb.rpc("bloqueos", de)) ?? []) as Bloqueo[];
}

// La autorización vigente para seguir comprando viaja con lo que lee la ventanilla (el esquema app no se expone).
export async function autorizacionHojas(id: string): Promise<{ motivo: string } | null> {
  const sb = await crearCliente();
  return (ok(await sb.rpc("cobro_vehiculo", { p_vehiculo: id })) as { autorizacion?: { motivo: string } }).autorizacion ?? null;
}

// La marca de derecho al trabajo que rige hoy o va a regir (sin hasta: sigue). null: paga hoja de ruta.
export async function derechoTrabajo(id: string): Promise<{ desde: string; hasta: string | null; motivo: string; motivo_fin: string | null } | null> {
  const sb = await crearCliente();
  const marcas = (ok(await sb.from("v_derecho_trabajo").select("desde,hasta,motivo,motivo_fin").eq("vehiculo_id", id).order("desde", { ascending: false })) ?? []) as { desde: string; hasta: string | null; motivo: string; motivo_fin: string | null }[];
  return marcas.find((m) => m.hasta === null || (m.hasta > hoyIso() && m.hasta > m.desde)) ?? null;
}

// La última gestión que todavía se carga como dato del sistema anterior (la base rechaza las posteriores; solo CON).
// No lanza: si no se puede leer (p. ej. la web antes que la migración), la ficha sale sin el tope y manda la base.
export async function ultimaGestionPrevia(): Promise<number | null> {
  const sb = await crearCliente();
  const r = await sb.rpc("ultima_gestion_previa");
  if (r.error) console.error(`ultima_gestion_previa: ${r.error.code} ${r.error.message}`);
  return (r.data as number | null) ?? null;
}

// Hojas previas de un vehículo (v_hojas_previas: las ven ADM, CON, VEN y FIS; AUX recibe vacío).
export async function hojasPrevias(id: string): Promise<HojaPrevia[]> {
  const sb = await crearCliente();
  return (ok(await sb.from("v_hojas_previas").select("*").eq("vehiculo_id", id).order("gestion", { ascending: false })) ?? []) as HojaPrevia[];
}
