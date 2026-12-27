"use server";

import { ConDetalle, crearAccion } from "@/lib/accion";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { mensajeDeError } from "@/lib/errores";
import { formatearFecha } from "@/lib/buscar";
import { codigo, cuenta, Invalida, moneda, texto, uuid, vigenciaPlan } from "@/lib/configuracion-entrada";
import { codigoMadre, largoHijo } from "@/lib/cuentas-plan";
import { leerUso, type Hecho, type TipoUso } from "@/lib/plan-uso";
import { contabilizarTodo, textoResumen, type Lote } from "@/lib/contabilizar";
import { LECTURA } from "@/lib/menu";
import type { Personas } from "@/lib/plan-arbol";
import { ArchivoInvalido, leerPlan, MAX_BYTES } from "@/lib/plan-csv";
import { UUID } from "@/lib/socios-entrada";
import { hayClaveServicio, otorgarPermisoPlan } from "@/lib/supabase/admin";
import { claveDeQuienEsta } from "@/lib/supabase/verificar-clave";
import { abrirPlanConClave } from "@/lib/usuarios-nucleo";

// El plan se ve en /plan y lo usan Configuración, Cajas y los libros: se refresca todo.
const accion = crearAccion("plan", "/", "CON", "ADM");
const MOSTRAR = 100;

// Con un plan activo, la base exige este permiso en todo lo que cambia un plan (20270208350000): se abre aquí, con la contraseña de quien usa el sistema.
export const abrirCambios = accion(async (f, rpc) => {
  const clave = String(f.get("clave") ?? "");
  if (!clave || clave.length > 200) throw new Invalida("Escribe tu contraseña.", "clave");
  if (!hayClaveServicio()) throw new Invalida("Abrir los cambios del plan no está habilitado: falta la clave de servicio (SUPABASE_SERVICE_ROLE_KEY) en el servidor. Avisa a soporte.");
  const yo = await claveDeQuienEsta();
  await abrirPlanConClave(yo.verificar, rpc, () => otorgarPermisoPlan(yo.id), clave);
  return { ok: "Cambios del plan abiertos por 10 minutos." };
});

export const cerrarCambios = accion(async (_f, rpc) => {
  await rpc("cerrar_permiso_plan", {});
  return { ok: "Cambios del plan cerrados." };
});

export const crearPlan = accion(async (f, rpc) => {
  const copia = f.get("base") === "copia";
  await rpc(copia ? "copiar_plan" : "crear_plan", { p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true) });
  return { ok: copia ? "Borrador creado con las cuentas del plan actual. Ajústalo abajo." : "Borrador vacío creado. Agrega sus cuentas abajo, empezando por las clases." };
});

export const quitarCuenta = accion(async (f, rpc) => {
  await rpc("quitar_cuenta", { p_cuenta_id: uuid(f, "cuenta") });
  return { ok: `Cuenta ${String(f.get("codigo"))} quitada del borrador.` };
});

type FilaError = { fila: number; codigo: string | null; error: string };

// Revisar y aplicar leen el mismo archivo y llaman a la misma RPC; solo cambia p_aplicar. Al aplicar, la base vuelve a validar todo.
async function importar(f: FormData, rpc: (n: string, a: Record<string, unknown>) => Promise<unknown>, aplicar: boolean) {
  const plan = uuid(f, "plan");
  const huella = String(f.get("huella") ?? "");
  if (!/^[0-9a-f]{32}$/.test(huella)) throw new Invalida("Recarga la página e intenta de nuevo.");
  const archivo = f.get("archivo");
  if (!(archivo instanceof File) || archivo.size === 0) throw new Invalida("Elige el archivo CSV del plan.");
  if (/\.xlsx?$/i.test(archivo.name)) throw new Invalida("Eso es un archivo de Excel. En Excel usa «Guardar como» y elige «CSV UTF-8 (delimitado por comas)».");
  if (archivo.size > MAX_BYTES) throw new Invalida(`El archivo pesa ${Math.ceil(archivo.size / 1024)} KB y el máximo es ${MAX_BYTES / 1024} KB.`);
  const contenido = await archivo.text();
  if (contenido.includes("\uFFFD")) throw new Invalida("El archivo no está en UTF-8. En Excel usa «Guardar como» y elige «CSV UTF-8».");
  let lectura;
  try {
    lectura = leerPlan(contenido);
  } catch (e) {
    if (e instanceof ArchivoInvalido) throw new Invalida(e.message);
    throw e;
  }
  const mostrar = (l: string[], total: number) => (l.length > MOSTRAR ? [...l.slice(0, MOSTRAR), `…y ${total - MOSTRAR} más.`] : l);
  if (lectura.total) {
    const n = lectura.parcial ? `${lectura.total} o más` : String(lectura.total);
    throw new ConDetalle(`El archivo tiene ${n} errores de forma. Corrígelos y vuelve a revisar: después se comprueban las reglas del plan (padres, clases, duplicados). No se guardó nada.`, mostrar(lectura.errores, lectura.total));
  }

  // La base compara, en la misma transacción que reemplaza, la huella del contenido que la persona vio con la de ahora.
  const err = (await rpc("importar_plan_cuentas_si", { p_plan_id: plan, p_filas: lectura.filas, p_aplicar: aplicar, p_huella: huella })) as FilaError[];
  if (err.length) {
    const lineas = err.map((e) => `Fila ${lectura.origen[e.fila - 1] ?? e.fila}${e.codigo ? ` · cuenta ${e.codigo}` : ""}: ${e.error}`);
    // La API devuelve como máximo 1000 filas: con más, el total real puede ser mayor.
    const n = err.length >= 1000 ? "1000 o más" : String(err.length);
    throw new ConDetalle(`El archivo tiene ${n} errores. No se guardó nada.`, mostrar(lineas, err.length));
  }
  const total = lectura.filas.length, mov = lectura.filas.filter((x) => x.imputable === true).length;
  return `${total} cuentas: ${mov} de movimiento y ${total - mov} de agrupación.`;
}

export const revisarPlan = accion(async (f, rpc) => ({ ok: `Revisión sin errores: ${await importar(f, rpc, false)} Todavía no se guardó nada.` }));
export const aplicarPlan = accion(async (f, rpc) => ({ ok: `Importado: ${await importar(f, rpc, true)} Ya puedes activar el plan.` }));

// Las personas de una cuenta, de a una página: solo se piden al abrirla. Solo lectura.
export async function personasDeCuenta(cuenta: string, buscar: string, pagina: number): Promise<{ datos: Personas } | { error: string }> {
  await exigirRol(...LECTURA);
  if (!UUID.test(cuenta) || !Number.isInteger(pagina) || pagina < 1 || pagina > 10000) return { error: "Pedido no válido." };
  const { data, error } = await (await crearCliente()).rpc("plan_personas", { p_cuenta: cuenta, p_buscar: String(buscar).slice(0, 80), p_pagina: pagina });
  if (error) return { error: error.code ? mensajeDeError(error).mensaje : "No se pudo cargar. Intenta de nuevo." };
  return { datos: data as Personas };
}

type SinResolver = { reglas: { concepto: string; sentido: string; moneda: string | null; cuenta: string }[]; cajas: { caja: string; cuenta: string }[]; deudas: { cuenta: string; tipo: "cobrar" | "pagar" }[]; otras: { cuenta: string; usos: string }[] };
const lineasSinResolver = (r: SinResolver) => [
  ...r.reglas.map((x) => `Concepto ${x.concepto} (${x.sentido}${x.moneda ? `, ${x.moneda}` : ""}): la cuenta ${x.cuenta} no sirve en este plan.`),
  ...r.cajas.map((x) => `Caja ${x.caja}: la cuenta ${x.cuenta} no sirve en este plan.`),
  ...r.deudas.map((x) => `Deudas por ${x.tipo}: la cuenta ${x.cuenta} no sirve en este plan; esas deudas no se podrán ${x.tipo} hasta corregirlo.`),
  ...r.otras.map((x) => `La cuenta ${x.cuenta} no sirve en este plan y la usa: ${x.usos}.`),
];

// Lo que quedaría sin resolver al activar este plan, para mostrarlo ANTES de confirmar. Solo lectura (la base lo calcula con lo que hoy usa cada cuenta).
export async function pendientesDelPlan(plan: string): Promise<{ pendientes: string[] } | { error: string }> {
  await exigirRol("CON", "ADM");
  if (!UUID.test(plan)) return { error: "Plan no válido." };
  const { data, error } = await (await crearCliente()).rpc("sin_resolver_plan", { p_plan_id: plan });
  if (error) return { error: error.code ? mensajeDeError(error).mensaje : "No se pudo comprobar. Intenta de nuevo." };
  return { pendientes: lineasSinResolver(data as SinResolver) };
}

export const activarPlan = accion(async (f, rpc) => {
  const { plan, desde } = vigenciaPlan(f, "plan", "desde");
  // Se vuelve a calcular aquí: la confirmación aparte es obligatoria aunque alguien llame la acción sin pasar por la pantalla.
  const antes = lineasSinResolver((await rpc("sin_resolver_plan", { p_plan_id: plan })) as SinResolver);
  if (antes.length && f.get("entiendo") !== plan) {
    throw new ConDetalle(`Cosas que no encuentran su cuenta en este plan: ${antes.length}. Marca que lo entiendes para activarlo igual, o corrígelas antes.`, antes);
  }
  const r = (await rpc("activar_plan", { p_plan_id: plan, p_vigente_desde: desde })) as SinResolver;
  // Los cobros que quedaron sin asiento por no haber plan vigente se contabilizan ahora. Si falla, la activación ya está hecha y no se deshace.
  const resumen = await contabilizarTodo(() => rpc("contabilizar_pendientes", { p_limite: 200 }) as Promise<Lote>).catch(() => null);
  const base = `Plan activado: rige desde el ${formatearFecha(desde)}.${resumen?.contabilizadas ? ` Se contabilizaron ${resumen.contabilizadas} cobros que esperaban asiento.` : ""}${
    resumen === null ? " No se pudieron contabilizar los cobros pendientes: usa «Contabilizar pendientes»."
    : resumen.fallo ? ` Quedaban ${resumen.pendientes} sin asiento antes del fallo («${resumen.fallo}»): usa «Contabilizar pendientes» para seguir.`
    : resumen.pendientes > 0 ? ` Quedan ${resumen.pendientes} cobros sin asiento: usa «Contabilizar pendientes» y mira sus motivos.` : ""}`;
  const lineas = lineasSinResolver(r);
  if (!lineas.length) return { ok: `${base} Todo lo que usa una cuenta la encuentra.` };
  return {
    ok: `${base} Quedan ${lineas.length} sin resolver: lo que usa esas cuentas puede quedar sin asiento (y el periodo no se puede cerrar) o no dejar registrarse, hasta corregirlo o volver el plan a borrador.`,
    detalle: lineas,
  };
});

export const desactivarPlan = accion(async (f, rpc) => {
  const plan = uuid(f, "plan");
  const motivo = texto(f, "motivo", "Motivo", 200, true);
  if (f.get("confirmo") !== plan) throw new Invalida("Confirma que quieres volver este plan a borrador.");
  await rpc("desactivar_plan", { p_plan_id: plan, p_motivo: motivo });
  return { ok: "El plan volvió a borrador. Puedes corregirlo, importar cuentas de nuevo y activarlo." };
});

export const contabilizarPendientes = accion(async (_f, rpc) => textoResumen(await contabilizarTodo(() => rpc("contabilizar_pendientes", { p_limite: 200 }) as Promise<Lote>), (n) => `${n} ${n === 1 ? "cobro" : "cobros"}`));

// CTB-07. Un campo vacío quita la equivalencia; escrito y sin elegir de la lista, se rechaza: se guardaría vacío y sin aviso.
export const guardarEquivalencias = accion(async (f, rpc) => {
  const pares = f.getAll("origen").map(String).map((o) => {
    const campo = `eq-${o}`, destino = String(f.get(campo) ?? "").trim();
    if (!destino && String(f.get(`${campo}-texto`) ?? "").trim()) throw new Invalida("Elige la cuenta de la lista, o deja el campo vacío.", campo);
    return [o, destino ? cuenta(f, campo) : null];
  });
  await rpc("guardar_equivalencias_plan", { p_plan: uuid(f, "plan"), p_equivalencias: Object.fromEntries(pares) });
  return { ok: "Equivalencias guardadas." };
});

export const pasarSaldos = accion(async (f, rpc) => {
  const plan = uuid(f, "plan");
  if (f.get("confirmo") !== plan) throw new Invalida("Confirma que quieres pasar los saldos al plan nuevo.");
  const r = (await rpc("traspasar_saldos_plan", { p_plan: plan })) as { fecha: string; asientos: number; saldos: number; reglas: number };
  return {
    ok: `Saldos pasados con fecha ${formatearFecha(r.fecha)}: ${r.saldos} en ${r.asientos} ${r.asientos === 1 ? "asiento" : "asientos"}.${r.reglas ? ` Reglas contables puestas al día: ${r.reglas}.` : ""}`,
    detalle: ["Si hay cobros sin asiento, usa «Contabilizar pendientes».", "Compara cajas, deudas y ahorro con los libros en Contabilidad, Control de saldos."],
  };
});

// CTB-10. La base rechaza el código repetido, la madre que recibe movimientos y apagar una cuenta en uso o con saldo, y dice por qué.
export const agregarCuenta = accion(async (f, rpc) => {
  // «raiz»: una clase, que no va dentro de nada (su código es de una cifra).
  const madre = f.get("madre") === "raiz" ? "" : cuenta(f, "madre"), cod = cuenta(f, "codigo");
  if (codigoMadre(cod) !== madre) {
    throw new Invalida(madre ? `El código de una cuenta dentro de ${madre} empieza con ${madre} y tiene ${largoHijo(madre)} cifras.` : "El código de una clase es de una sola cifra.", "codigo");
  }
  const nombre = texto(f, "nombre", "Nombre", 120, true)!;
  const datos = {
    p_plan_id: uuid(f, "plan"), p_codigo: cod, p_nombre: nombre, p_naturaleza: String(f.get("naturaleza")), p_clase: String(f.get("clase")),
    p_requiere_auxiliar: f.get("auxiliar") === "si", p_moneda: moneda(f, "moneda"), p_rubro_eeff: texto(f, "rubro", "Rubro", 120),
  };
  if (!["", "no", "cobrar", "pagar"].includes(String(f.get("uso") ?? "")) && nombre.length > 80) throw new Invalida("Con un uso, el nombre admite hasta 80 caracteres.", "nombre");
  const uso = leerUso(f);
  const agregada = `Cuenta ${cod}, ${nombre}, agregada.`;
  if (!uso) {
    await rpc("agregar_cuenta", { ...datos, p_imputable: f.get("grupo") !== "si" });
    return { ok: f.get("uso") === "no" ? `${agregada} Solo contabilidad: no sale en ninguna pantalla de cobro ni de pago.` : agregada };
  }
  // La cuenta y su uso, en una sola transacción: o las dos, o nada.
  const r = (await rpc("agregar_cuenta_con_uso", { ...datos, p_uso: uso })) as Omit<Hecho, "tipo" | "moneda" | "ahorro">;
  const hecho: Hecho = { ...r, tipo: (uso.tipo === "deuda" ? uso.deuda : uso.tipo) as TipoUso, moneda: datos.p_moneda, ahorro: uso.caja === "ahorro" };
  const caja = `${r.conservan ? " Quienes cobraban en la única caja que había la tienen ahora asignada, y siguen igual." : ""}${
    r.unica ? " Es la única caja de este tipo y moneda: también la usará quien cobre sin caja asignada." : ""}`;
  return { ok: agregada + caja, valor: JSON.stringify(hecho) };
});

export const renombrarCuenta = accion(async (f, rpc) => {
  await rpc("renombrar_cuenta", { p_cuenta_id: uuid(f, "cuenta"), p_nombre: texto(f, "nombre", "Nombre", 120, true), p_rubro_eeff: texto(f, "rubro", "Rubro", 120) });
  return { ok: "Cambios guardados." };
});

export const cambiarEstadoCuenta = accion(async (f, rpc) => {
  const activa = f.get("activa") === "si";
  await rpc("cambiar_estado_cuenta", { p_cuenta_id: uuid(f, "cuenta"), p_activa: activa, p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: `Cuenta ${String(f.get("codigo"))} ${activa ? "encendida" : "apagada"}.` };
});
