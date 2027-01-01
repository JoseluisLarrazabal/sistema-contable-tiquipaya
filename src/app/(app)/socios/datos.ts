import { notFound } from "next/navigation";
import { crearCliente } from "@/lib/supabase/server";
import type { Linea } from "./campos";
import type { Movimiento, Saldo } from "../ahorros/acciones";
import type { PrimeraSemana } from "@/lib/ahorro-habitual";
import { hoyIso } from "@/lib/fechas";
import { UUID } from "@/lib/socios-entrada";
import { adelantoDe, deudaDe, leerDatosCobro } from "@/lib/cobro-vehiculo";
import { formatearPlaca } from "@/lib/buscar";
import { monto } from "../cuentas/comun";
import type { Moneda } from "../cuentas/datos";

export const idValido = (id: string) => (UUID.test(id) ? id : notFound());

// Lecturas por las vistas v_* (security_invoker): la RLS ya limita a ADM y CON de la organización. Un error de lectura llega a error.tsx.
export type Persona = { id: string; codigo: string; nombre: string; documento: string | null; tipo: "natural" | "juridica"; telefono: string | null; es_socio: boolean; subcuenta: number; direccion: string | null; tipo_ingreso: string | null; fecha_nacimiento: string | null };
export type Vehiculo = { id: string; codigo: string; modalidad: string; linea_id: string | null; linea_nombre: string | null; baja_fecha: string | null; placa_actual: string | null; titular_id: string | null; titular_codigo: string | null; titular_nombre: string | null; anio: number | null; nota: string | null; es_doble: boolean; nro_movil: string | null; modelo: string | null;
  placa_ultima: string | null; ultimo_titular_id: string | null }; // de baja no hay placa_actual ni titular_id: quedan los últimos
export type CambioCategoria = { desde: string; motivo: string; anterior_nombre: string | null; linea_nombre: string; created_at: string };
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
    sb.from("v_vehiculos").select("*").eq("ultimo_titular_id", id).order("baja_fecha", { ascending: false, nullsFirst: true }).order("codigo"),
    lineas(),
    sb.from("v_historial_vehiculo").select("vehiculo_id,vigente_hasta").eq("persona_id", id).not("vigente_hasta", "is", null).order("vigente_hasta", { ascending: false }),
  ]);
  const persona = ok(p) as Persona | null;
  if (!persona) notFound();
  // El ahorro se lee aparte: recién con la persona confirmada.
  const [saldo, movs, primera] = await Promise.all([sb.rpc("ahorro_por_vehiculo", { p_persona: id }), sb.rpc("ahorro_movimientos", { p_persona: id }), sb.rpc("ahorro_desde", { p_persona: id })]);
  // PGRST202: los minutos entre publicar el código y aplicar la migración.
  const ahorrado = ((saldo.error?.code === "PGRST202" ? null : ok(saldo)) ?? []) as Saldo[];
  const movimientos = (ok(movs) ?? []) as Movimiento[];
  const primeras = ((primera.error?.code === "PGRST202" ? null : ok(primera)) ?? []) as PrimeraSemana[];
  const vehiculos = (ok(v) ?? []) as Vehiculo[];
  // Los que ya no son suyos, con la placa que tenían entonces. Los de baja que terminaron con esta persona van en la tabla de vehículos.
  const suyos = ((ok(t) ?? []) as { vehiculo_id: string; vigente_hasta: string }[]).filter((s) => !vehiculos.some((x) => x.id === s.vehiculo_id && x.baja_fecha));
  const placas = suyos.length ? ((ok(await sb.from("v_historial_vehiculo").select("vehiculo_id,valor,vigente_desde").eq("tipo", "placa").in("vehiculo_id", suyos.map((s) => s.vehiculo_id)).order("vigente_desde", { ascending: false })) ?? []) as Historia[]) : [];
  const anteriores = suyos.map((s) => ({ id: s.vehiculo_id, hasta: s.vigente_hasta, placa: placas.find((x) => x.vehiculo_id === s.vehiculo_id && x.vigente_desde <= s.vigente_hasta)?.valor ?? null }));
  const codigos = (ok(await sb.rpc("codigos_persona", { p_persona: id })) ?? []) as CodigoPlan[];
  return { persona, codigos, ahorrado, primeras, movimientos, afiliaciones: (ok(a) ?? []) as Afiliacion[], vehiculos, anteriores, lineas: l };
}

export async function fichaVehiculo(id: string) {
  const sb = await crearCliente();
  const [v, h, l, c] = await Promise.all([
    sb.from("v_vehiculos").select("*").eq("id", id).maybeSingle(),
    sb.from("v_historial_vehiculo").select("*").eq("vehiculo_id", id).order("vigente_desde", { ascending: false }),
    lineas(),
    sb.from("v_categorias_vehiculo").select("desde,motivo,anterior_nombre,linea_nombre,created_at").eq("vehiculo_id", id).order("desde", { ascending: false }).order("created_at", { ascending: false }),
  ]);
  const vehiculo = ok(v) as Vehiculo | null;
  if (!vehiculo) notFound();
  return { vehiculo, historia: (ok(h) ?? []) as Historia[], lineas: l, categorias: (ok(c) ?? []) as CambioCategoria[] };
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

// Lo de una persona dado de baja con fecha de hoy; lo que cerró una misma baja comparte «cuando» (solo ADM y CON).
export type BajaDeHoy = { tipo: "vehiculo" | "afiliacion"; id: string; cuando: string | null };
export async function bajasDeHoy(persona: string): Promise<BajaDeHoy[]> {
  const sb = await crearCliente();
  return (ok(await sb.rpc("bajas_de_hoy", { p_persona: persona })) ?? []) as BajaDeHoy[];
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

// Lo que conviene ver antes de dar de baja (no lo impide): las cuentas pendientes del socio (persona null: solo se va un vehículo), lo que deben los vehículos y lo que ya pagaron por adelantado.
// Si no se puede leer, lo dice en vez de tumbar la ficha.
export async function deudasAlBaja(persona: string | null, vehiculos: Vehiculo[]): Promise<string[]> {
  const sb = await crearCliente();
  const [cuentas, ...cobros] = await Promise.all([
    persona ? sb.rpc("lista_obligaciones", { p_filtros: { tipo: "cobrar", persona_id: persona } }) : null,
    ...vehiculos.map((v) => sb.rpc("cobro_vehiculo", { p_vehiculo: v.id })),
  ]);
  const avisos: string[] = [];
  const fallo = [cuentas, ...cobros].find((r) => r?.error)?.error;
  if (fallo) {
    console.error(`deudas al dar de baja: ${fallo.code} ${fallo.message}`);
    avisos.push("No se pudo revisar si debe algo o si pagó por adelantado: míralo en Cobrar y en Cuentas antes de confirmar.");
  }
  const totales = (cuentas?.data as { totales: { moneda: Moneda; saldo: number }[] } | null)?.totales ?? [];
  for (const t of totales) if (Number(t.saldo) > 0) avisos.push(`Debe ${monto(t.saldo, t.moneda)} en Cuentas.`);
  cobros.forEach((r, i) => {
    if (!r.data) return;
    const d = leerDatosCobro(r.data as Record<string, unknown>);
    const [debe, adelanto] = [deudaDe(d), adelantoDe(d)];
    const p = vehiculos[i].placa_actual;
    const quien = `El vehículo ${p ? formatearPlaca(p) : vehiculos[i].codigo}`;
    if (debe) avisos.push(`${quien} ${debe}. De baja ya no se le puede cobrar.`);
    if (adelanto) avisos.push(`${quien} ${adelanto}. La baja no devuelve ese dinero.`);
  });
  return avisos;
}
