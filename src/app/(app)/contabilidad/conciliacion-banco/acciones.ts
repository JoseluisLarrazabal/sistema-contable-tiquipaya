"use server";

import { crearAccion } from "@/lib/accion";
import { fecha, Invalida, texto, uuid } from "@/lib/configuracion-entrada";
import { aBs } from "@/lib/dinero";
import { parsearSaldo, TIPOS_BANCO, TIPOS_LIBROS } from "@/lib/conciliacion-banco";
import { UUID } from "@/lib/socios-entrada";

const RUTA = "/contabilidad/conciliacion-banco";
const accion = crearAccion("conciliacion-banco", RUTA, "CON", "ADM");
const soloAdm = crearAccion("conciliacion-banco", RUTA, "ADM");
const ids = (f: FormData, k: string) => {
  const l = f.getAll(k).map(String);
  if (l.some((x) => !UUID.test(x))) throw new Invalida("Falta un dato: recarga la página e intenta de nuevo.");
  return l;
};

export const relacionar = accion(async (f, rpc) => {
  await rpc("relacionar_banco", { p_caja_id: uuid(f, "caja"), p_movs: ids(f, "mov"), p_operaciones: ids(f, "operacion"), p_nota: texto(f, "nota", "Nota", 200) });
  return { ok: "Relacionados." };
});

export const relacionarAuto = accion(async (f, rpc) => {
  const n = (await rpc("relacionar_banco_auto", { p_caja_id: uuid(f, "caja"), p_corte: fecha(f, "corte") })) as number;
  return n ? { ok: n === 1 ? "Se relacionó 1 par." : `Se relacionaron ${n} pares.` } : { ok: "No quedó nada que coincida sin dudas. Relaciona el resto a mano.", alerta: true };
});

export const deshacer = accion(async (f, rpc) => {
  await rpc("deshacer_relacion_banco", { p_grupo: uuid(f, "grupo"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Relación deshecha: sus movimientos vuelven a estar pendientes." };
});

export const clasificar = accion(async (f, rpc) => {
  const banco = f.get("lado") === "banco", id = uuid(f, "id"), tipo = String(f.get("tipo") ?? "");
  if (!Object.hasOwn(banco ? TIPOS_BANCO : TIPOS_LIBROS, tipo)) throw new Invalida("Elige qué es.", "tipo");
  const nota = texto(f, "nota", "Nota", 200);
  if (!nota && ["otro", "error_banco", "error_libro"].includes(tipo)) throw new Invalida("Explica de qué se trata.", "nota");
  await rpc("clasificar_partida_banco", { p_caja_id: uuid(f, "caja"), p_mov: banco ? id : null, p_operacion: banco ? null : id, p_tipo: tipo, p_nota: nota });
  return { ok: "Movimiento explicado." };
});

export const cerrar = accion(async (f, rpc) => {
  const saldo = parsearSaldo(String(f.get("saldo") ?? ""));
  if (saldo === null) throw new Invalida("Escribe el saldo del extracto, por ejemplo 14500,00.", "saldo");
  const id = await rpc("cerrar_conciliacion_banco", { p_caja_id: uuid(f, "caja"), p_corte: fecha(f, "corte"), p_saldo_banco: aBs(saldo) });
  return { ok: "Conciliación cerrada.", ir: `${RUTA}/${id}` };
});

export const reabrir = soloAdm(async (f, rpc) => {
  await rpc("reabrir_conciliacion_banco", { p_cierre: uuid(f, "cierre"), p_motivo: texto(f, "motivo", "Motivo", 200, true) });
  return { ok: "Conciliación reabierta. La versión cerrada se conserva." };
});
