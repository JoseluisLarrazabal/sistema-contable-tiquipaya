"use server";

import { crearAccion } from "@/lib/accion";
import { anioGestion, cuenta, codigo, codigoSerie, desdeFondo, moneda, numeroInicial, SERIES, texto, tipoCaja, uuid } from "@/lib/configuracion-entrada";

const accion = crearAccion("configuracion", "/configuracion", "CON", "ADM");
// Las series las fija solo ADM: lo exige la base y aquí se corta antes.
const accionAdm = crearAccion("configuracion", "/configuracion", "ADM");

export const abrirGestion = accion(async (f, rpc) => {
  const anio = anioGestion(f, "anio");
  await rpc("abrir_gestion", { p_anio: anio });
  return { ok: `Gestión ${anio} abierta.` };
});

export const configurarSerie = accionAdm(async (f, rpc) => {
  const cod = codigoSerie(f, "serie");
  const ultimo = numeroInicial(f, "ultimo");
  await rpc("configurar_serie", { p_codigo: cod, p_nombre: SERIES[cod], p_ultimo: ultimo });
  return { ok: `Serie ${cod} guardada: el primer recibo será el N.º ${ultimo + 1}.` };
});

export const guardarCaja = accion(async (f, rpc) => {
  await rpc("guardar_caja", {
    p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true), p_tipo: tipoCaja(f, "tipo"),
    p_moneda: moneda(f, "moneda"), p_cuenta_codigo: cuenta(f, "cuenta"),
  });
  return { ok: "Caja guardada." };
});

export const guardarFondo = accion(async (f, rpc) => {
  await rpc("guardar_centro_costo", { p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true), p_vigente_desde: desdeFondo(f, "desde") });
  return { ok: "Fondo creado." };
});

export const cerrarFondo = accion(async (f, rpc) => {
  await rpc("cerrar_centro_costo", { p_id: uuid(f, "fondo"), p_vigente_hasta: desdeFondo(f, "hasta"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Fondo cerrado." };
});

export const guardarLinea = accion(async (f, rpc) => {
  await rpc("guardar_linea", { p_codigo: codigo(f, "codigo"), p_nombre: texto(f, "nombre", "Nombre", 80, true) });
  return { ok: "Línea guardada." };
});
