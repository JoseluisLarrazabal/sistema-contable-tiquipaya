import { test } from "node:test";
import assert from "node:assert/strict";
import { estadoCobro, marcarAnulados, marcasIniciales, yaAnulado } from "./anulacion.ts";

const rs = [
  { operacion_id: "a", anulable: true }, { operacion_id: "b", anulable: true }, { operacion_id: "c", anulable: false },
];

test("un recibo suelto abre solo ese marcado", () => {
  assert.deepEqual([...marcasIniciales({ operacion: "b" }, rs)], ["b"]);
});
test("un recibo suelto que no se puede anular no se marca", () => {
  assert.equal(marcasIniciales({ operacion: "c" }, rs).size, 0);
});
test("un cobro completo marca todos los anulables", () => {
  assert.deepEqual([...marcasIniciales({ grupo: "g" }, rs)], ["a", "b"]);
});
test("detecta el error de recibo ya anulado", () => {
  assert.ok(yaAnulado("El recibo HR 000012 ya está anulado."));
  assert.ok(!yaAnulado("Escribe el motivo de la anulación (al menos 3 letras)."));
});
test("estado de un cobro según sus recibos", () => {
  assert.equal(estadoCobro([{ anulado: false }, { anulado: false }]), "vigente");
  assert.equal(estadoCobro([{ anulado: true }, { anulado: false }]), "parcial");
  assert.equal(estadoCobro([{ anulado: true }, { anulado: true }]), "anulado");
});
test("marcarAnulados solo toca los ids dados", () => {
  const r = marcarAnulados([{ operacion_id: "a", anulado: false }, { operacion_id: "b", anulado: false }], ["b"]);
  assert.deepEqual(r.map((x) => x.anulado), [false, true]);
});
