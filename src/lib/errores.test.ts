import { test } from "node:test";
import assert from "node:assert/strict";
import { MENSAJE_GENERICO, mensajeDeError } from "./errores.ts";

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
  assert.equal(m("en_revision"), "el periodo de la fecha 05/12/2026 está en revisión");
  assert.equal(m("cerrado"), "el periodo de la fecha 05/12/2026 está cerrado");
});
