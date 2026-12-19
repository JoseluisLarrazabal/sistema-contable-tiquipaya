import test from "node:test";
import assert from "node:assert/strict";
import { validarIngreso, VACIA_INGRESO, type EntradaIngreso } from "./ingresos-entrada.ts";

const V = "11111111-1111-4111-8111-111111111111";
const base: EntradaIngreso = { ...VACIA_INGRESO, concepto: "REPO", importe: "25,00", pagador: "Taller Uno" };
const campo = (e: Partial<EntradaIngreso>) => { const r = validarIngreso({ ...base, ...e }); return r.ok ? "ok" : r.campo; };

test("datos válidos: nombre libre, cantidad e importe en bolivianos, fondo siempre presente", () => {
  const r = validarIngreso({ ...base, cantidad: "2", importe: "50" });
  assert.ok(r.ok);
  assert.deepEqual(r.ok && r.datos, { concepto: "REPO", cantidad: 2, importe: 50, fondo: null, pagador: "Taller Uno" });
});
test("con vehículo o persona manda el id y no el nombre; glosa y respaldo solo si hay", () => {
  const r = validarIngreso({ ...base, pagador: "", vehiculo: V, glosa: " g ", respaldo: "R1" });
  assert.deepEqual(r.ok && r.datos, { concepto: "REPO", cantidad: 1, importe: 25, fondo: null, glosa: "g", respaldo: "R1", vehiculo_id: V });
  assert.ok((validarIngreso({ ...base, pagador: "", persona: V }) as { datos: Record<string, unknown> }).datos.persona_id);
});
test("exactamente un pagador", () => {
  assert.equal(campo({ pagador: "" }), "pagador");
  assert.equal(campo({ vehiculo: V }), "pagador");
  assert.equal(campo({ pagador: "   " }), "pagador");
  assert.equal(campo({ pagador: "", vehiculo: "x" }), "pagador");
});
test("importe: mínimo 0,10 y máximo 999.999,99", () => {
  assert.equal(campo({ importe: "0,09" }), "importe");
  assert.equal(campo({ importe: "0,10" }), "ok");
  assert.equal(campo({ importe: "999999,99" }), "ok");
  assert.equal(campo({ importe: "1000000" }), "importe");
  assert.equal(campo({ importe: "" }), "importe");
});
test("cantidad entera de 1 a 999", () => {
  for (const c of ["0", "1000", "1,5", "-1", "", "a"]) assert.equal(campo({ cantidad: c }), "cantidad", c);
  assert.equal(campo({ cantidad: "999" }), "ok");
});
test("caracteres invisibles o de dirección de texto: se rechazan en nombre, glosa y respaldo", () => {
  for (const x of ["\u202e", "\u200b", "\u00ad", "\u3164", "\u0007"]) {
    assert.equal(campo({ pagador: `Ana${x}` }), "pagador", "pagador " + x.charCodeAt(0));
    assert.equal(campo({ glosa: `a${x}b` }), "glosa", "glosa " + x.charCodeAt(0));
    assert.equal(campo({ respaldo: `a${x}b` }), "respaldo", "respaldo " + x.charCodeAt(0));
  }
  assert.equal(campo({ glosa: "línea 1\nlínea 2" }), "ok");
  assert.equal(campo({ pagador: "\ud83d" }), "pagador");
});
