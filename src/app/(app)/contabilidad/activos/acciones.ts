"use server";

import { crearAccion } from "@/lib/accion";
import { fecha, uuid } from "@/lib/configuracion-entrada";
import { uuidOpcional } from "@/lib/socios-entrada";
import { formatearFecha } from "@/lib/buscar";
import { fechaReal } from "@/lib/fechas";
import { asientoAnio, asientoNumero, categoria, costo, datosCalculo, depInicial, estado, fechaCompra, Invalida, marcado, texto } from "@/lib/activos-entrada";

// Alta y corrección y la baja de activos fijos. Solo Contabilidad y Administración escriben; el resto consulta.
const accion = crearAccion("activos", "/contabilidad", "CON", "ADM");

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

// Sin «id» es alta: el código se numera solo en la base. Con «id» corrige el activo que ya existe.
export const guardarActivo = accion(async (f, rpc) => {
  const id = crudo(f, "id") ? uuid(f, "id") : null;
  const compra = fechaCompra(f, "fecha_compra"), total = costo(f, "costo");
  const datos = {
    categoria: categoria(f, "categoria"),
    nombre: texto(f, "nombre", "Nombre", 100, true),
    fecha_compra: compra,
    costo: total,
    ubicacion: texto(f, "ubicacion", "Ubicación", 100, false),
    responsable: texto(f, "responsable", "Responsable", 100, false),
    asiento_numero: asientoNumero(f, "asiento_numero"),
    asiento_anio: asientoAnio(f, "asiento_anio"),
    estado: estado(f, "estado"),
    ...depInicial(f),
    ...datosCalculo(f, compra, total),
  };
  try {
    await rpc("guardar_activo", { p_id: id, p_datos: datos });
  } catch (e) {
    const campo = e instanceof Invalida && (/asiento/i.test(e.message) ? "asiento_numero" : /el motivo del cambio/.test(e.message) ? "motivo" : null);
    throw campo ? new Invalida((e as Invalida).message, campo) : e; // bajo su campo
  }
  return id ? { ok: "Activo guardado." } : { ok: "Activo registrado.", ir: "/contabilidad/activos" };
});

// No se borra: se da de baja con motivo, y si está en los libros sale su asiento. El motivo queda en la bitácora.
export const darBajaActivo = accion(async (f, rpc) => {
  const id = uuid(f, "id");
  const motivo = texto(f, "motivo", "Motivo de la baja", 200, true)!;
  if (!marcado(f, "confirmo")) throw new Invalida("Marca la casilla para confirmar que das de baja este activo.", "confirmo");
  const dia = fecha(f, "fecha");
  if (!dia) throw new Invalida("Fecha de la baja: es obligatoria.", "fecha");
  await rpc("dar_baja_activo", { p_id: id, p_datos: { fecha: dia, motivo, recibo: uuidOpcional(f, "recibo"), sin_asiento: marcado(f, "sin_asiento") } });
  return { ok: "Activo dado de baja." };
});

export const anularBajaActivo = accion(async (f, rpc) => {
  await rpc("anular_baja_activo", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Baja anulada: el activo vuelve a estar en uso." };
});

export const registrarDepreciacion = accion(async (f, rpc) => {
  const hasta = crudo(f, "hasta"), total = Number(crudo(f, "total"));
  if (!fechaReal(hasta) || !(total > 0)) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  const r = (await rpc("registrar_depreciacion", { p_hasta: hasta, p_total: total })) as { numero: number };
  return { ok: `Depreciación al ${formatearFecha(hasta)} registrada: asiento ${r.numero}/${hasta.slice(0, 4)}.` };
});

export const anularDepreciacion = accion(async (f, rpc) => {
  await rpc("anular_depreciacion", { p_id: uuid(f, "id"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Depreciación anulada. Ese mes se puede volver a calcular." };
});
