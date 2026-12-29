import { sinInternos } from "@/lib/errores";
import type { Feriado } from "@/lib/feriados";
import { NO_COBRA, type Cobra } from "@/lib/menu";
import { leerTodas } from "@/lib/cobro-envio";
import type { CambioFondo } from "@/lib/distribucion";
import { crearCliente } from "@/lib/supabase/server";
import { tasaDelDia } from "@/lib/tasa";
import type { Usuario } from "@/lib/usuarios-nucleo";
import type { Concepto, LineaRegla, Tarifa } from "@/lib/conceptos";
import type { CuentaPlan } from "@/lib/cuentas-plan";

// Lecturas por vistas v_* (security_invoker) y la RPC estado_configuracion. Un error de lectura llega a error.tsx.
export type Item = { clave: string; titulo: string; ok: boolean; aviso: boolean; detalle: string; ruta: string };
export type Gestion = { id: string; anio: number; fecha_inicio: string; fecha_fin: string; estado: string };
export type Serie = { codigo: string; nombre: string; ultimo: number; usada: boolean; anio: number | null }; // anio: null en CXC y CXP, que no se reinician
export type Caja = { id: string; codigo: string; nombre: string; tipo: string; moneda: string; cuenta_codigo: string; banco: string | null; numero_cuenta: string | null; uso: "general" | "ahorro" | null };
export type UsuarioCaja = { id: string; email: string; rol: string | null; nombre: string | null }; // rol: solo ADM y CON
export type Asignacion = { user_id: string; codigo: string; nombre: string; tipo: string; moneda: string; habitual: boolean };
export type TasaHoy = { fecha: string; valor: number | null; de?: string; fuente: string | null; evidencia: string | null; ultima: { fecha: string; valor: number; fuente: string } | null };
export type Tasa = { fecha: string; valor: number; fuente: string; evidencia: string; registrado_por: string | null; registrado_en: string; usada: boolean };
export type Fondo = { id: string; codigo: string; nombre: string; vigente_desde: string; vigente_hasta: string | null };
export type Linea = { id: string; codigo: string; nombre: string };

function ok<T>(r: { data: T | null; error: { message: string } | null }): T {
  if (r.error) throw new Error(r.error.message);
  return (r.data ?? []) as T;
}

export async function estado(): Promise<Item[]> {
  const sb = await crearCliente();
  return (ok(await sb.rpc("estado_configuracion")) as Item[]).map((i) => ({ ...i, titulo: sinInternos(i.titulo), detalle: sinInternos(i.detalle ?? "") }));
}
export async function imprimeHoja(): Promise<boolean> {
  return (ok(await (await crearCliente()).from("v_ajustes").select("imprimir_hoja_ruta")) as { imprimir_hoja_ruta: boolean }[])[0]?.imprimir_hoja_ruta ?? true;
}
export async function delegadoCobra(): Promise<Cobra> {
  const a = (ok(await (await crearCliente()).from("v_ajustes").select("delegado_hojas, delegado_ahorro")) as { delegado_hojas: boolean; delegado_ahorro: boolean }[])[0];
  return a ? { hojas: a.delegado_hojas, ahorro: a.delegado_ahorro } : NO_COBRA;
}
export async function gestiones(): Promise<Gestion[]> {
  return ok(await (await crearCliente()).from("v_gestiones").select("*").order("anio", { ascending: false }));
}
export async function series(): Promise<Serie[]> {
  return ok(await (await crearCliente()).from("v_series").select("codigo,nombre,ultimo,usada,anio").order("codigo"));
}
export async function cajas(): Promise<Caja[]> {
  return ok(await (await crearCliente()).from("v_cajas_catalogo").select("*").order("codigo"));
}
export async function usuariosDeCaja(): Promise<UsuarioCaja[]> {
  return ok(await (await crearCliente()).rpc("usuarios_de_caja")) as UsuarioCaja[];
}
export async function asignaciones(): Promise<Asignacion[]> {
  return ok(await (await crearCliente()).from("v_caja_usuarios").select("user_id,codigo,nombre,tipo,moneda,habitual")) as Asignacion[];
}
export async function tasaDeHoy(): Promise<TasaHoy> {
  return ok(await tasaDelDia(await crearCliente())) as unknown as TasaHoy;
}
export async function tasas(): Promise<Tasa[]> {
  return ok(await (await crearCliente()).rpc("tipos_cambio", { p_limite: 60 })) as Tasa[];
}
export async function fondos(): Promise<Fondo[]> {
  return ok(await (await crearCliente()).from("v_centros_costo").select("*").order("codigo"));
}
export async function lineas(): Promise<Linea[]> {
  return ok(await (await crearCliente()).from("v_lineas").select("id,codigo,nombre").order("codigo"));
}

export type Plan = { id: string; codigo: string; nombre: string; vigente_desde: string | null; estado: "borrador" | "futuro" | "vigente" | "reemplazado"; cuentas: number; imputables: number; huella: string };
export type Pendiente = { motivo: string | null; n: number };

export async function usuarios(): Promise<Usuario[]> {
  return ok(await (await crearCliente()).rpc("listar_usuarios")) as Usuario[];
}
// Planes de la organización, el más reciente primero: los borradores arriba, después por vigencia.
export async function planes(): Promise<Plan[]> {
  const sb = await crearCliente();
  const [p, c, h] = await Promise.all([
    sb.from("v_planes").select("id,codigo,nombre,vigente_desde,estado,created_at").order("created_at", { ascending: false }),
    sb.from("v_planes_cuentas").select("plan_id,cuentas,imputables"),
    sb.rpc("huellas_planes"),
  ]);
  const hu = new Map(ok(h as { data: { plan_id: string; huella: string }[] | null; error: { message: string } | null }).map((x) => [x.plan_id, x.huella]));
  const n = new Map(ok(c as { data: { plan_id: string; cuentas: number; imputables: number }[] | null; error: { message: string } | null }).map((x) => [x.plan_id, x]));
  return ok(p as { data: Plan[] | null; error: { message: string } | null }).map((x) => ({ ...x, cuentas: n.get(x.id)?.cuentas ?? 0, imputables: n.get(x.id)?.imputables ?? 0, huella: hu.get(x.id) ?? "" }));
}

// CTB-07. El último plan activado, si reemplaza a otro: qué cuentas del anterior tienen saldo o uso y cuáles cambian de código.
export type CambioPlan = {
  plan: string; codigo: string; nombre: string; desde: string; rige: boolean; con_saldo: number; faltan: number;
  cambian: { codigo: string; nombre: string; clase: string; moneda: string; saldo: number; destino: string | null; fijo: string | null; pasada: boolean }[];
};
export async function cambioPlan(): Promise<CambioPlan | null> {
  const c = ok(await (await crearCliente()).rpc("cambio_plan")) as CambioPlan | []; // sin cambio de plan, la base devuelve nulo
  return Array.isArray(c) ? null : c;
}

// Todas las cuentas de un plan, encendidas o no.
export async function cuentasDelPlan(plan: string): Promise<CuentaPlan[]> {
  const sb = await crearCliente();
  const todas: CuentaPlan[] = [];
  for (;;) { // PostgREST corta en 1000 filas y un plan admite 2000
    const lote = ok(await sb.from("v_cuentas").select("id,codigo,nombre,nivel,naturaleza,clase,imputable,requiere_auxiliar,moneda,rubro_eeff,activa")
      .eq("plan_id", plan).order("codigo").range(todas.length, todas.length + 999)) as CuentaPlan[];
    todas.push(...lote);
    if (lote.length < 1000) return todas;
  }
}

// Cobros sin asiento agrupados por motivo (la vista devuelve como máximo 1000 filas: con más, el total mostrado es el de esas filas).
export async function cobrosSinAsiento(): Promise<{ total: number; motivos: Pendiente[] }> {
  const filas = ok(await (await crearCliente()).from("v_operaciones_pendientes").select("motivo")) as { motivo: string | null }[];
  const m = new Map<string | null, number>();
  filas.forEach((f) => m.set(f.motivo, (m.get(f.motivo) ?? 0) + 1));
  return { total: filas.length, motivos: [...m].map(([motivo, n]) => ({ motivo, n })).sort((a, b) => b.n - a.n) };
}

export type CuentaImputable = { codigo: string; nombre: string; moneda: string; requiere_auxiliar: boolean; clase: string; rubro_eeff: string | null };
export async function conceptos(): Promise<Concepto[]> {
  return ok(await (await crearCliente()).from("v_conceptos").select("*").order("codigo"));
}
export async function concepto(codigo: string): Promise<Concepto | null> {
  const r = await (await crearCliente()).from("v_conceptos").select("*").eq("codigo", codigo).maybeSingle();
  if (r.error) throw new Error(r.error.message);
  return r.data as Concepto | null;
}
export async function tarifas(codigo: string): Promise<Tarifa[]> {
  return ok(await (await crearCliente()).from("v_tarifas").select("*").eq("concepto", codigo).order("vigente_desde", { ascending: false }));
}
// Con un concepto: todas sus versiones (historial y programadas). Sin él, solo las vigentes de todos: la lista no usa el resto y PostgREST corta en 1000 filas.
export async function reglas(codigo?: string): Promise<LineaRegla[]> {
  const q = (await crearCliente()).from("v_reglas").select("*");
  return ok(await (codigo ? q.eq("concepto", codigo) : q.eq("vigente", true)).order("n"));
}
// Lo que rige hoy y lo programado de todos los conceptos: reglas, fondos y precios. Por páginas: con muchos artículos pasa de 1000 filas.
export async function distribucion(hoy: string): Promise<{ reglas: LineaRegla[]; cambios: CambioFondo[]; precios: Pick<Tarifa, "concepto" | "vigente_desde" | "precio">[] }> {
  const sb = await crearCliente();
  const rige = `vigente.eq.true,vigente_desde.gt.${hoy}`;
  const todo = <T,>(lee: (d: number, h: number) => PromiseLike<{ data: unknown; error: { message: string } | null }>) =>
    leerTodas<T>(async (d, h) => ok(await lee(d, h) as { data: T[]; error: null })).then((x) => { if (!x) throw new Error("distribución: demasiadas filas"); return x; });
  const [reglas, cambios, precios] = await Promise.all([
    todo<LineaRegla>((d, h) => sb.from("v_reglas").select("*").or(rige).order("regla_id").order("n").range(d, h)),
    todo<CambioFondo>((d, h) => sb.from("v_concepto_fondos").select("*").gt("vigente_desde", hoy).order("concepto").order("vigente_desde").range(d, h)),
    todo<Pick<Tarifa, "concepto" | "vigente_desde" | "precio">>((d, h) => sb.from("v_tarifas").select("concepto,vigente_desde,precio").or(rige).order("concepto").order("vigente_desde").range(d, h)),
  ]);
  return { reglas, cambios, precios };
}
// La base no deja usar una cuenta de cajas y bancos para deudas, inventario ni contrapartidas (app.es_disponibilidad): no se ofrece.
export const noEsDinero = (c: CuentaImputable) => c.rubro_eeff?.trim().toLowerCase() !== "disponibilidades";

// Cuentas donde se puede registrar: imputables y activas del plan que rige hoy.
export async function cuentasImputables(): Promise<CuentaImputable[]> {
  const sb = await crearCliente();
  const plan = ok(await sb.from("v_planes").select("id").eq("estado", "vigente").limit(1)) as { id: string }[];
  if (!plan[0]) return [];
  const deCaja = new Set((await cajas()).map((k) => k.cuenta_codigo)); // la cuenta de una caja no es de ingreso ni de gasto: la base la rechaza
  const todas = ok(await sb.from("v_cuentas").select("codigo,nombre,moneda,requiere_auxiliar,clase,rubro_eeff").eq("plan_id", plan[0].id).eq("imputable", true).eq("activa", true).order("codigo")) as CuentaImputable[];
  return todas.filter((c) => !deCaja.has(c.codigo));
}

export type CuentaDeuda = { cuenta_codigo: string; tipo: "cobrar" | "pagar"; nombre: string | null; moneda: string | null; rinde: boolean };
export async function cuentasDeuda(): Promise<CuentaDeuda[]> {
  return ok(await (await crearCliente()).from("v_cuentas_deuda").select("cuenta_codigo,tipo,nombre,moneda,rinde").order("cuenta_codigo"));
}

export type CierreConfig = {
  cajas: { codigo: string; nombre: string; moneda: string; tipo: string; destino: string | null }[];
  bancos: { codigo: string; nombre: string; moneda: string; uso: string }[]; faltante: string; sobrante: string; salta_domingo: boolean; delegado_supervisor: string | null;
};
export async function cierreConfiguracion(): Promise<CierreConfig> {
  return ok(await (await crearCliente()).rpc("cierre_configuracion")) as CierreConfig;
}

export type CuentasCambio = { ganancia: string | null; perdida: string | null; fondo: string | null };
export async function cuentasCambio(): Promise<CuentasCambio> {
  return ok(await (await crearCliente()).rpc("ajuste_cambio_configuracion")) as CuentasCambio;
}

export async function feriados(): Promise<Feriado[]> {
  return ok(await (await crearCliente()).from("v_feriados").select("*").order("fecha")) as Feriado[];
}
