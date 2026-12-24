import { test } from "node:test";
import assert from "node:assert/strict";
import { filtrarPendientes, totalDebe } from "./frecuencias.ts";

const filas = [
  { placa: "8801RDM", codigo: "DEMO-V9", titular: "Pedro Limachi Gutiérrez", debe: 51 },
  { placa: null, codigo: "R-12", titular: "María Ñusta", debe: 3 },
];

test("busca por placa con o sin espacio, código y titular sin tildes", () => {
  assert.equal(filtrarPendientes(filas, "8801 rdm").length, 1);
  assert.equal(filtrarPendientes(filas, "r-12")[0].codigo, "R-12");
  assert.equal(filtrarPendientes(filas, "gutierrez")[0].codigo, "DEMO-V9");
  assert.equal(filtrarPendientes(filas, "maria nusta").length, 1);
  assert.equal(filtrarPendientes(filas, "zzz").length, 0);
  assert.equal(filtrarPendientes(filas, "  ").length, 2);
});

test("el total suma lo que se ve", () => {
  assert.equal(totalDebe(filas), 54);
  assert.equal(totalDebe(filtrarPendientes(filas, "r12")), 3);
});
