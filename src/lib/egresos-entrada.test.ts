import test from "node:test";
import assert from "node:assert/strict";
import { validarEgreso, VACIA, type EntradaEgreso } from "./egresos-entrada.ts";

const base: EntradaEgreso = { ...VACIA, caja: "ING", concepto: "MATERIAL", importe: "120,50", beneficiario: "Tiqueo  Ortiz ", glosa: "Resmas de papel", respaldo: "Factura 123" };
const mal = (e: Partial<EntradaEgreso>) => validarEgreso({ ...base, ...e });

test("egreso válido: nombre libre con espacios colapsados, importe en Bs", () => {
  const r = validarEgreso(base);
  assert.ok(r.ok);
  assert.deepEqual(r.datos, { caja: "ING", concepto: "MATERIAL", importe: 120.5, glosa: "Resmas de papel", respaldo: "Factura 123", beneficiario: "Tiqueo Ortiz" });
  assert.equal(r.neto, 12050);
});

test("persona registrada: va persona_id y se ignora el texto", () => {
  const id = "56780a4f-947d-46c3-8d8a-2c05262b1b99";
  const r = mal({ persona: id, beneficiario: "otro" });
  assert.ok(r.ok);
  assert.equal(r.datos.persona_id, id);
  assert.ok(!("beneficiario" in r.datos));
  assert.ok(!mal({ persona: "no-es-uuid" }).ok);
});

test("sin beneficiario, glosa o respaldo: rechazado con el campo", () => {
  for (const [e, campo] of [[{ beneficiario: "  " }, "beneficiario"], [{ glosa: " " }, "glosa"], [{ respaldo: "" }, "respaldo"]] as const) {
    const r = mal(e);
    assert.ok(!r.ok && r.campo === campo, campo);
  }
});

test("importe: positivo, hasta 999.999,99 y con a lo sumo 2 decimales", () => {
  for (const i of ["", "0", "-5", "1,234", "abc", "1000000"]) assert.ok(!mal({ importe: i }).ok, i);
  assert.ok(mal({ importe: "999999,99" }).ok);
});

test("caracteres de control y bidi: no en beneficiario ni respaldo; la glosa admite saltos de línea", () => {
  assert.ok(!mal({ beneficiario: "Ana\u202Ex" }).ok);
  assert.ok(!mal({ respaldo: "r\u0007" }).ok);
  assert.ok(!mal({ glosa: "g\u200F" }).ok);
  assert.ok(mal({ glosa: "línea uno\nlínea dos" }).ok);
});

test("retenciones: vacías no cuentan; las llenas necesitan cuenta, importe y respaldo, y suman menos que el importe", () => {
  assert.ok(mal({ retenciones: [{ cuenta: "", base: "", importe: "", respaldo: "" }] }).ok);
  assert.ok(!mal({ retenciones: [{ cuenta: "", base: "", importe: "10", respaldo: "R1" }] }).ok);
  assert.ok(!mal({ retenciones: [{ cuenta: "X", base: "", importe: "10", respaldo: "" }] }).ok);
  assert.ok(!mal({ retenciones: [{ cuenta: "X", base: "", importe: "120,50", respaldo: "R1" }] }).ok);
  const r = mal({ retenciones: [{ cuenta: "X", base: "100", importe: "13", respaldo: "R1" }] });
  assert.ok(r.ok);
  assert.equal(r.neto, 10750);
  assert.deepEqual(r.datos.retenciones, [{ cuenta: "X", importe: 13, respaldo: "R1", base: 100 }]);
});

test("la entrada que no es texto no rompe la validación", () => {
  assert.ok(!validarEgreso({ ...base, caja: 5 as unknown as string }).ok);
  assert.ok(validarEgreso({ ...base, retenciones: "x" as unknown as [] }).ok); // no es lista: se trata como sin retenciones
});
