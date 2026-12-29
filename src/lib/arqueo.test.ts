import { test } from "node:test";
import assert from "node:assert/strict";
import { armarCortes, conteoObsoleto, motivoAnulacion, notaAjuste, parsearCantidad, textoDiferencia, totalContado, contadoEnCero } from "./arqueo.ts";

const BOB = [200, 100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1];

test("parsearCantidad: enteros, vacío es cero y lo demás se rechaza", () => {
  assert.equal(parsearCantidad("26"), 26);
  assert.equal(parsearCantidad(" 3 "), 3);
  assert.equal(parsearCantidad(""), 0);
  for (const x of ["-1", "1,5", "1.5", "a", "1e3", "12345678", "1000001"]) assert.equal(parsearCantidad(x), null, x);
});

test("totalContado suma en centavos exactos, también con monedas de centavos", () => {
  assert.equal(totalContado(BOB, ["1", "", "2", "", "", "", "", "", "3", "1", "7"]), 20000 + 10000 + 150 + 20 + 70);
  assert.equal(totalContado(BOB, new Array(11).fill("")), 0);
  assert.equal(totalContado(BOB, ["x"]), 0, "una cantidad inválida no suma");
});

test("armarCortes deja solo los cortes con cantidad y la clave como la espera la base", () => {
  assert.deepEqual(armarCortes(BOB, ["", "", "", "", "", "", "", "", "2", "", "1"]), { "0.5": 2, "0.1": 1 });
  assert.deepEqual(armarCortes(BOB, ["1"]), { "200": 1 });
  assert.deepEqual(armarCortes(BOB, ["", " "]), {}); // nada escrito
  assert.deepEqual(armarCortes(BOB, ["0"]), { "200": 0 }); // caja vacía: el cero escrito cuenta
});

test("textoDiferencia dice faltan, sobran o cuadra", () => {
  assert.equal(textoDiferencia(-2000, "BOB"), "Faltan Bs 20,00");
  assert.equal(textoDiferencia(550, "BOB"), "Sobran Bs 5,50");
  assert.equal(textoDiferencia(0, "BOB"), "La caja cuadra");
  assert.equal(textoDiferencia(-100, "USD"), "Faltan USD 1,00");
});

test("motivoAnulacion pide al menos 3 letras y recorta", () => {
  assert.deepEqual(motivoAnulacion("  error de semana "), { ok: true, motivo: "error de semana" });
  assert.deepEqual(motivoAnulacion("error\n de\t semana\r\n"), { ok: true, motivo: "error de semana" });
  assert.equal(motivoAnulacion("ab").ok, false);
  assert.equal(motivoAnulacion(" a \n\n ").ok, false);
  assert.equal(motivoAnulacion("x".repeat(301)).ok, false);
});

test("conteoObsoleto: un conteo sin cerrar ya no es vigente en la base; uno cerrado se queda", () => {
  assert.equal(conteoObsoleto({ estado: "pendiente" }, null), true);
  assert.equal(conteoObsoleto({ estado: "pendiente" }, "x"), false);
  assert.equal(conteoObsoleto({ estado: "cerrado" }, null), false);
  assert.equal(conteoObsoleto(null, null), false);
});

test("notaAjuste: un ajuste anulado no dice «Regularizado»", () => {
  const a = { motivo: "Billete", preparado_por: "con@x", autorizado_por: "adm@x", recibo: "AJ 000001", anulado: false };
  assert.equal(notaAjuste(a)[0], "Regularizado");
  assert.deepEqual(notaAjuste({ ...a, anulado: true }),
    ["Ajuste anulado", " (AJ 000001): la diferencia sigue sin regularizar. Cuenta la caja de nuevo."]);
  assert.equal(notaAjuste({ ...a, recibo: null, anulado: null })[0], "Ajuste preparado");
});

test("contar cero se confirma; con dólares contados no está vacía", () => {
  assert.equal(contadoEnCero(0, 0), true);
  assert.equal(contadoEnCero(0, 500), false);
  assert.equal(contadoEnCero(100, 0), false);
});
