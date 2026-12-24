import test from "node:test";
import assert from "node:assert/strict";
import { validarEgreso, VACIA, type EntradaEgreso } from "./egresos-entrada.ts";

const base: EntradaEgreso = { ...VACIA, caja: "ING", concepto: "MATERIAL", importe: "120,50", beneficiario: "Tiqueo  Ortiz ", glosa: "Resmas de papel", respaldo: "Factura 123" };
const mal = (e: Partial<EntradaEgreso>) => validarEgreso({ ...base, ...e });

test("egreso válido: nombre libre con espacios colapsados, importe en Bs", () => {
  const r = validarEgreso(base);
  assert.ok(r.ok);
  assert.deepEqual(r.datos, { caja: "ING", concepto: "MATERIAL", importe: 120.5, glosa: "Resmas de papel", respaldo: "Factura 123", beneficiario: "Tiqueo Ortiz" });
  assert.equal(r.importe, 12050);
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

test("importe: de 0,10 a 999.999,99 (lo que el monto en letras puede escribir) y con a lo sumo 2 decimales", () => {
  for (const i of ["", "0", "-5", "1,234", "abc", "1000000", "0,05", "0,09"]) assert.ok(!mal({ importe: i }).ok, i);
  assert.ok(mal({ importe: "0,10" }).ok);
  assert.ok(mal({ importe: "999999,99" }).ok);
});

test("caracteres de control, bidi e invisibles: no en beneficiario, glosa ni respaldo; la glosa admite saltos de línea", () => {
  assert.ok(!mal({ beneficiario: "Ana\u202Ex" }).ok);
  assert.ok(!mal({ respaldo: "r\u0007" }).ok);
  assert.ok(!mal({ glosa: "g\u200F" }).ok);
  assert.ok(mal({ glosa: "línea uno\nlínea dos" }).ok);
  assert.ok(mal({ beneficiario: "Ana\tPérez" }).ok); // la base también colapsa los espacios ASCII
});

test("invisibles (ancho cero, guion blando, rellenos hangul, U+061C, U+2060, U+FEFF) y NUL: rechazados, también en los bordes del texto", () => {
  for (const c of ["\u061c", "\u200b", "\u200c", "\u200d", "\u2060", "\ufeff", "\u0000", "\u00ad", "\u115f", "\u1160", "\u3164", "\uffa0"]) {
    for (const campo of ["beneficiario", "glosa", "respaldo"] as const) {
      const r = mal({ [campo]: `${c}Servicio${c}Tiqueo${c}` });
      assert.ok(!r.ok && r.campo === campo, `${campo} U+${c.charCodeAt(0).toString(16)}`);
    }
  }
});

test("las retenciones ya no existen: la clave sobrante no viaja a la base", () => {
  const r = validarEgreso({ ...base, retenciones: [{ cuenta: "X", importe: "10" }] } as unknown as EntradaEgreso);
  assert.ok(r.ok);
  assert.ok(!("retenciones" in r.datos));
});

test("la entrada que no es texto no rompe la validación", () => {
  assert.ok(!validarEgreso({ ...base, caja: 5 as unknown as string }).ok);
});

test("fondo: no viaja; lo pone el servidor según el concepto", () => {
  const sin = validarEgreso(base);
  assert.ok(sin.ok && !("fondo" in sin.datos));
  const viejo = validarEgreso({ ...base, fondo: " F1 " } as unknown as EntradaEgreso);
  assert.ok(viejo.ok && !("fondo" in viejo.datos));
});

test("el beneficiario viaja en NFC", () => {
  const r = mal({ beneficiario: "Mun\u0303oz" });
  assert.ok(r.ok && r.datos.beneficiario === "Mu\u00f1oz");
});

test("un sustituto suelto (emoji cortado) se rechaza en beneficiario, glosa y respaldo", () => {
  for (const campo of ["beneficiario", "glosa", "respaldo"] as const) assert.ok(!mal({ [campo]: "ab\ud83d" }).ok, campo);
  assert.ok(mal({ glosa: "ok \ud83d\ude00" }).ok);
});
