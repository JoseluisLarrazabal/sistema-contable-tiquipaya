import { notFound } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";
import type { Linea } from "./campos";
import { UUID } from "@/lib/socios-entrada";

export const idValido = (id: string) => (UUID.test(id) ? id : notFound());

// Lecturas por las vistas v_* (security_invoker): la RLS ya limita a ADM y CON de la organización. Un error de lectura llega a error.tsx.
export type Persona = { id: string; codigo: string; nombre: string; documento: string | null; tipo: "natural" | "juridica"; telefono: string | null; fecha_nacimiento: string | null; tipo_ingreso: string | null; ahorro_habitual: number | null; es_socio: boolean; subcuenta: number };
export type Vehiculo = { id: string; codigo: string; modalidad: string; linea_id: string | null; linea_nombre: string | null; baja_fecha: string | null; placa_actual: string | null; titular_id: string | null; titular_codigo: string | null; titular_nombre: string | null; anio: number | null; nota: string | null; es_doble: boolean; nro_movil: string | null };
export type Historia = { vehiculo_id: string; tipo: "placa" | "titular"; valor: string; persona_id: string | null; vigente_desde: string; vigente_hasta: string | null };
export type HojaPrevia = { vehiculo_id: string; gestion: number; hojas: number; exento: boolean; motivo: string | null; updated_at: string };
export type Afiliacion = { id: string; linea_codigo: string; linea_nombre: string; vigente_desde: string; vigente_hasta: string | null };

function ok<T>(r: { data: T | null; error: { message: string } | null }): T | null {
  if (r.error) throw new Error(r.error.message);
  return r.data;
}

export async function lineas(): Promise<Linea[]> {
  const sb = await crearCliente();
  return ok(await sb.from("v_lineas").select("id,codigo,nombre").order("codigo")) ?? [];
}

export async function fichaPersona(id: string) {
  const sb = await crearCliente();
  const [p, a, v, l, ah, ahm] = await Promise.all([
    sb.from("v_personas").select("id,codigo,nombre,documento,tipo,telefono,fecha_nacimiento,tipo_ingreso,ahorro_habitual,es_socio,subcuenta").eq("id", id).maybeSingle(),
    sb.from("v_afiliaciones").select("id,linea_codigo,linea_nombre,vigente_desde,vigente_hasta").eq("persona_id", id).order("vigente_desde", { ascending: false }),
    sb.from("v_vehiculos").select("*").eq("titular_id", id).order("codigo"),
    lineas(),
    sb.rpc("ahorro_de_persona", { p_persona: id }),
    sb.rpc("ahorro_movimientos", { p_persona: id }),
  ]);
  const persona = ok(p) as Persona | null;
  if (!persona) notFound();
  return { persona, afiliaciones: (ok(a) ?? []) as Afiliacion[], vehiculos: (ok(v) ?? []) as Vehiculo[], lineas: l,
    ahorros: (ok(ah) ?? []) as { moneda: string; saldo: number }[],
    movimientosAhorro: (ok(ahm) ?? []) as { operacion_id: string; fecha: string; serie: string; numero: number; moneda: string; importe: number; anulado: boolean; fuera_plazo: string }[] };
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

// La autorización vigente para seguir comprando viaja con lo que lee la ventanilla (el esquema app no se expone).
export async function autorizacionHojas(id: string): Promise<{ motivo: string } | null> {
  const sb = await crearCliente();
  return (ok(await sb.rpc("cobro_vehiculo", { p_vehiculo: id })) as { autorizacion?: { motivo: string } }).autorizacion ?? null;
}

// Hojas previas de un vehículo (v_hojas_previas: las ven ADM, CON, VEN y FIS; AUX recibe vacío).
export async function hojasPrevias(id: string): Promise<HojaPrevia[]> {
  const sb = await crearCliente();
  return (ok(await sb.from("v_hojas_previas").select("*").eq("vehiculo_id", id).order("gestion", { ascending: false })) ?? []) as HojaPrevia[];
}
