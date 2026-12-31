"use server";

import { crearAccion } from "@/lib/accion";
import { entero, fecha, Invalida, texto, uuid } from "@/lib/socios-entrada";
import { parsearMonto } from "@/lib/dinero";
import { fechaReal } from "@/lib/fechas";
import { conQueHacer, novedades } from "@/lib/planilla";

const crear = crearAccion("planillas", "/contabilidad", "CON", "ADM");
const accion = (hacer: Parameters<typeof crear>[0]) => {
  const enviar = crear(hacer);
  return async (f: FormData) => {
    const r = await enviar(f);
    return r.error ? { ...r, error: conQueHacer(r.error) } : r;
  };
};
// La huella del cálculo que la persona vio; si cambió algo, la base no aprueba y pide recargar.
function huella(f: FormData) {
  const h = String(f.get("huella") ?? "");
  if (!/^[0-9a-f]{32}$/.test(h)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  return h;
}

export const abrirPlanilla = accion(async (f, rpc) => {
  const [clase, mes = ""] = String(f.get("mes") ?? "").split("|");
  if (!fechaReal(mes)) throw new Invalida("Elige el mes.", "mes");
  return { ok: "Planilla abierta.", ir: `/contabilidad/planillas/${await rpc("abrir_planilla", { p_mes: mes, p_clase: clase })}` };
});

export const guardarLinea = accion(async (f, rpc) => {
  const lista = (k: string) => f.getAll(k).map((v) => String(v).trim());
  const importes = lista("importe"), deudas = lista("deuda");
  const n = novedades(lista("concepto").map((concepto, i) => ({ concepto, escrito: importes[i] ?? "", importe: parsearMonto(importes[i] ?? ""), deuda: deudas[i] ?? "" })));
  if (!n.ok) throw new Invalida(n.error, "novedades");
  await rpc("guardar_planilla_linea", { p_planilla: uuid(f, "planilla"), p_trabajador: uuid(f, "trabajador"), p_dias: String(f.get("dias") ?? "").trim() ? entero(f, "dias", "Días trabajados", 0, 30) : null, p_novedades: n.lista });
  return { ok: `${texto(f, "nombre", "Nombre", 200) ?? "Trabajador"}: guardado.` };
});

// El promedio escrito a mano va siempre con su origen; vacío, lo calcula la base.
function promedioEscrito(f: FormData, campoMotivo: string) {
  const escrito = String(f.get("promedio") ?? "").trim(), centavos = escrito ? parsearMonto(escrito) : null;
  if (escrito && !centavos) throw new Invalida("Escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 1234 o 1.234,00), o déjalo vacío.", "promedio");
  const motivo = texto(f, campoMotivo, "De dónde sale", 200);
  if (centavos && !motivo) throw new Invalida("Escribe de dónde sale ese promedio.", campoMotivo);
  return { promedio: centavos ? centavos / 100 : null, motivo };
}

export const guardarAguinaldo = accion(async (f, rpc) => {
  const { promedio, motivo } = promedioEscrito(f, "motivo");
  await rpc("guardar_aguinaldo_linea", { p_planilla: uuid(f, "planilla"), p_trabajador: uuid(f, "trabajador"),
    p_dias: String(f.get("dias") ?? "").trim() ? entero(f, "dias", "Días del año", 0, 360) : null, p_promedio: promedio, p_motivo: motivo });
  return { ok: `${texto(f, "nombre", "Nombre", 200) ?? "Trabajador"}: guardado.` };
});

export const aprobarPlanilla = accion(async (f, rpc) => {
  const r = (await rpc("aprobar_planilla", { p_id: uuid(f, "id"), p_huella: huella(f) })) as { numero: number; fecha: string };
  return { ok: `Planilla aprobada: asiento ${r.numero}/${r.fecha.slice(0, 4)}. Lo de cada persona quedó por pagar en Cuentas.` };
});

export const anularPlanilla = accion(async (f, rpc) => {
  await rpc("anular_planilla", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Planilla anulada. Se puede volver a abrir." };
});

export const abrirFiniquito = accion(async (f, rpc) => ({
  ok: "Finiquito abierto.", ir: `/contabilidad/planillas/finiquito/${await rpc("abrir_finiquito", { p_trabajador: uuid(f, "trabajador", "Elige el trabajador.") })}`,
}));

function importes(f: FormData, campo: "otros" | "descuentos") {
  const lista = (k: string) => f.getAll(`${campo}_${k}`).map((v) => String(v).trim());
  const escritos = lista("importe"), deudas = lista("deuda");
  const n = novedades(lista("nombre").map((concepto, i) => ({ concepto, escrito: escritos[i] ?? "", importe: parsearMonto(escritos[i] ?? ""), deuda: deudas[i] ?? "" })), "escribe el detalle");
  if (!n.ok) throw new Invalida(n.error, campo);
  return n.lista.map(({ concepto, ...x }) => ({ nombre: concepto, ...x }));
}

export const guardarFiniquito = accion(async (f, rpc) => {
  const forzoso = String(f.get("forzoso") ?? "");
  if (!["si", "no"].includes(forzoso)) throw new Invalida("Indica si el retiro fue forzoso.", "forzoso");
  const vacacion = String(f.get("vacacion") ?? "").trim().replace(",", ".");
  if (vacacion && !/^\d{1,3}(\.\d)?$/.test(vacacion)) throw new Invalida("Escribe los días de vacación: 15 o 7,5.", "vacacion");
  const { promedio, motivo } = promedioEscrito(f, "promedio_motivo");
  await rpc("guardar_finiquito", { p_id: uuid(f, "id"), p_datos: {
    motivo: texto(f, "motivo", "Motivo del retiro", 100, true), forzoso: forzoso === "si", vacacion_dias: vacacion ? Number(vacacion) : null, promedio, promedio_motivo: promedio && motivo,
    estado_civil: texto(f, "estado_civil", "Estado civil", 30), edad: String(f.get("edad") ?? "").trim() ? entero(f, "edad", "Edad", 14, 100) : null,
    domicilio: texto(f, "domicilio", "Domicilio", 200), forma_pago: texto(f, "forma_pago", "Forma de pago", 100), otros: importes(f, "otros"), descuentos: importes(f, "descuentos"),
  } });
  return { ok: "Guardado. Revisa los importes antes de aprobar." };
});

export const aprobarFiniquito = accion(async (f, rpc) => {
  const vista = huella(f), dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Elige la fecha del asiento.", "fecha");
  const r = (await rpc("aprobar_finiquito", { p_id: uuid(f, "id"), p_huella: vista, p_fecha: dia })) as { numero: number; fecha: string };
  return { ok: `Finiquito aprobado: asiento ${r.numero}/${r.fecha.slice(0, 4)}.` };
});

export const anularFiniquito = accion(async (f, rpc) => {
  await rpc("anular_finiquito", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo_anular", "Motivo", 200, true) });
  return { ok: "Finiquito anulado. Se puede volver a hacer." };
});

// Trabajadores (PLA-01). Las reglas de fechas las decide la base; aquí solo se comprueba la forma.
function dia(f: FormData, k: string, etiqueta: string, obligatorio = false) {
  const v = String(f.get(k) ?? "").trim();
  if (!v && !obligatorio) return null;
  if (!fechaReal(v)) throw new Invalida(`${etiqueta}: elige la fecha.`, k);
  return v;
}
function contrato(f: FormData) {
  const centavos = parsearMonto(String(f.get("haber") ?? ""));
  if (!centavos) throw new Invalida("Escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 1234 o 1.234,00).", "haber");
  return { p_cargo: texto(f, "cargo", "Cargo", 80), p_haber: centavos / 100 };
}

export const registrarTrabajador = accion(async (f, rpc) => {
  const datos = { p_ingreso: dia(f, "ingreso", "Fecha de ingreso", true), ...contrato(f) };
  const registrado = { ok: "Trabajador registrado." };
  if (f.get("registrada") === "si") {
    await rpc("registrar_trabajador", { p_persona: uuid(f, "persona", "Elige a la persona de la lista.", "persona"), ...datos });
    return registrado;
  }
  // La base no escribe nada si el C.I. ya es de alguien o si hay otra persona con ese nombre: se pregunta y se vuelve a enviar.
  // «confirmado» dice a qué se contestó que sí: «homonimo» o el id de la persona que se mostró.
  const visto = f.get("confirmar") === "si" ? String(f.get("confirmado") ?? "") : "";
  const r = (await rpc("registrar_trabajador_nuevo", {
    p_nombre: texto(f, "nombre", "Nombre completo", 120, true), p_documento: texto(f, "documento", "C.I.", 30, true),
    p_telefono: texto(f, "telefono", "Teléfono", 30), ...datos,
    p_otro_homonimo: visto === "homonimo", p_usar_persona: visto && visto !== "homonimo" ? visto : null,
  })) as { existe?: { id: string; nombre: string }; homonimo?: string };
  if (r.existe) return {
    ok: "", valor: r.existe.id, si: "Usar a esta persona",
    confirmar: `Ese C.I. ya está en el sistema: es de ${r.existe.nombre}. Si usas a esta persona quedan sus datos ya registrados: el nombre y el teléfono que escribiste no se guardan.`,
  };
  if (r.homonimo) return {
    ok: "", valor: "homonimo", si: "Sí, es otra persona: registrar",
    confirmar: `Ya hay una persona con ese nombre (código ${r.homonimo}). Si es la misma persona, marca «Ya está registrado en el sistema» y búscala.`,
  };
  return registrado;
});

export const guardarContrato = accion(async (f, rpc) => {
  await rpc("guardar_trabajador_contrato", { p_trabajador: uuid(f, "trabajador"), p_desde: dia(f, "desde", "Desde", true), ...contrato(f) });
  return { ok: "Cargo y haber guardados." };
});

export const guardarFechas = accion(async (f, rpc) => {
  const quitar = f.get("quitar") === "si";
  await rpc("guardar_trabajador_fechas", { p_trabajador: uuid(f, "trabajador"), p_ingreso: quitar ? null : dia(f, "ingreso", "Fecha de ingreso"),
    p_retiro: quitar ? null : dia(f, "retiro", "Fecha de retiro"), p_quitar_retiro: quitar });
  return { ok: quitar ? "Se quitó la fecha de retiro." : "Fechas guardadas." };
});
