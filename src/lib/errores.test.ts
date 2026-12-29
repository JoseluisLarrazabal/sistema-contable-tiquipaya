import { test } from "node:test";
import assert from "node:assert/strict";
import { MENSAJE_GENERICO, mensajeDeError, sinInternos, sinRecarga } from "./errores.ts";

test("reglas de negocio: el mensaje de la BD tal cual", () => {
  assert.deepEqual(mensajeDeError({ code: "P0001", message: "La placa ya existe." }), { mensaje: "La placa ya existe.", esperado: true });
  assert.equal(mensajeDeError({ code: "P0002", message: "No existe." }).mensaje, "No existe.");
});

test("permiso y sesión vencida", () => {
  assert.match(mensajeDeError({ code: "42501" }).mensaje, /permiso/);
  const s = mensajeDeError({ code: "PGRST301", message: "JWT expired" });
  assert.match(s.mensaje, /sesión terminó/);
  assert.equal(s.esperado, true);
});

test("lo demás es genérico, no culpa a la red y se registra", () => {
  const r = mensajeDeError({ code: "XX000", message: "boom" });
  assert.deepEqual(r, { mensaje: MENSAJE_GENERICO, esperado: false });
  assert.doesNotMatch(r.mensaje, /conexión|red/i);
  assert.equal(mensajeDeError({}).esperado, false);
});

test("el mes que no está abierto se dice en castellano", () => {
  const m = (estado: string) => mensajeDeError({ code: "P0001", message: `el periodo de la fecha 2026-12-05 está ${estado}` }).mensaje;
  assert.equal(m("en_revision"), "El periodo de la fecha 05/12/2026 está en revisión.");
  assert.equal(m("cerrado"), "El periodo de la fecha 05/12/2026 está cerrado.");
});

test("las reglas de la base salen con mayúscula, punto, fecha e importe legibles", () => {
  const m = (message: string) => mensajeDeError({ code: "P0001", message }).mensaje;
  assert.equal(m("saldo insuficiente en la caja ING al 2026-12-29"), "Saldo insuficiente en la caja ING al 29/12/2026.");
  assert.equal(m("ahorrado Bs 35.00 por la placa 1010KAX"), "Ahorrado Bs 35,00 por la placa 1010KAX.");
  assert.equal(m("quedan USD 1234.50 y Bs -5,5"), "Quedan USD 1.234,50 y Bs -5,50.");
  assert.equal(m("El socio tiene Bs 1.234,50 (asiento AJ-2026-000001)."), "El socio tiene Bs 1.234,50 (asiento AJ-2026-000001).");
  assert.equal(m("AUX solo cobra Bs 15.00."), "AUX solo cobra Bs 15,00.");
  assert.equal(m("¿Ya está anulado?"), "¿Ya está anulado?");
});

test("los nombres internos de los usos no se muestran", () => {
  assert.equal(sinInternos("Concepto de la hoja de ruta (uso «hoja»)"), "Concepto de la hoja de ruta");
  assert.equal(mensajeDeError({ code: "P0001", message: "Falta configurar el concepto de ahorro (uso «ahorro»)." }).mensaje, "Falta configurar el concepto de ahorro.");
  assert.doesNotMatch(sinInternos("Aviso: falta un concepto activo con uso «deuda_entrada» o «deuda_salida»."), /_/);
});

test("sinRecarga: la frase sigue sin punto doble ni «recarga los datos»", () => {
  const de = (m: string) => sinRecarga(mensajeDeError({ code: "P0001", message: m }).mensaje);
  assert.equal(de("el precio cambió: recarga los datos y vuelve a registrar"), "El precio cambió");
  assert.equal(de("el concepto ya no está disponible"), "El concepto ya no está disponible");
});
