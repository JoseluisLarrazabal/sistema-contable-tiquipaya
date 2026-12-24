import test from "node:test";
import assert from "node:assert/strict";
import { cuadro, hojasConciliacion, nombreTipo, parsearSaldo, type Cerrada } from "./conciliacion-banco.ts";

const T11: Cerrada = {
  id: "1", corte: "2027-06-30", version: 1, creado: "2027-07-01T12:00:00Z", por: "con@smtt.example", reabierto: null, motivo: null, desde: null, relacionados: 2,
  caja: { codigo: "BCO", nombre: "Banco Uno", banco: "Banco Ficticio", moneda: "BOB" }, saldo_libros: 15000, saldo_extracto: 14500, total_banco: 0, total_libros: 500, banco: [],
  libros: [{ id: "a", fecha: "2027-06-30", descripcion: "Depósito", importe: 500, tipo: "transito", nota: null, comprobante: "TR-2027-000003", boleta: null }],
  extracto: [{ fecha: "2027-06-01", descripcion: "=1+1", numero: "1", importe: 10000, saldo: 10000 }],
};

test("T11: 500 en tránsito dejan la diferencia en cero", () => {
  assert.deepEqual(cuadro(T11, 14500), { libros: 1500000, banco: 1500000, diferencia: 0 });
  assert.equal(cuadro(T11, 14600).diferencia, 10000);
  // Una comisión de 12 que falta en los libros y centavos que en binario no son exactos.
  assert.equal(cuadro({ saldo_libros: 100.1, total_banco: -12, total_libros: 0.2 }, 87.9).diferencia, 0);
});

test("el saldo del extracto puede ser negativo", () => {
  assert.deepEqual(["14500", "-20,5", " 0 ", "", "-", "--5", "1.234,50"].map(parsearSaldo), [1450000, -2050, 0, null, null, null, null]);
});

test("cada partida dice qué es", () => {
  assert.equal(nombreTipo("banco", null), "Falta explicar");
  assert.equal(nombreTipo("banco", "despues"), "En los libros con fecha posterior");
  assert.equal(nombreTipo("libros", "despues"), "El banco lo registró después");
  assert.match(nombreTipo("libros", "transito"), /^En tránsito/);
});

test("el Excel lleva el cuadro, las partidas y el extracto, y ningún texto se ejecuta como fórmula", () => {
  const [c, e] = hojasConciliacion(T11, "SMTT");
  const plano = c.filas.map((f) => f.map((x) => (x && typeof x === "object" && "value" in x ? x.value : x)));
  assert.ok(plano.some((f) => f[0] === "Diferencia" && f[4] === 0));
  assert.ok(plano.some((f) => f[1] === "TR-2027-000003" && f[4] === 500));
  assert.deepEqual(e.filas[1][1], { value: "=1+1", type: String });
});
