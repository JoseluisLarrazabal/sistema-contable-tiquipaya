import assert from "node:assert/strict";
import { test } from "node:test";
import { evidenciaAjena, evidenciaBcb, tasaEn, tasaOficial } from "./bcb.ts";

const pagina = `<div>Bs 11,68/$us</div><table><tr><td>BANCO UNO</td><td>11,64</td><td>1.865.225,70</td></tr></table>
<table><tr><td>miércoles 23 de diciembre de 2026</td><td>11,67</td></tr>
  <tr> <td>lunes 28 de diciembre de 2026</td>
  <td> 11,68 </td></tr><tr><td>martes 1 de setiembre de 2026</td><td>9,9</td></tr>
  <tr><td>martes 29 de diciembre de 2026</td><td>s/d</td></tr><tr><td>jueves 31 de diciembre de 2026</td><td>0,00</td></tr></table>`;

test("tasaEn: la del día pedido, nunca la de otro día ni la de un banco", () => {
  assert.equal(tasaEn(pagina, "2026-12-28"), 11.68);
  assert.equal(tasaEn(pagina, "2026-12-23"), 11.67);
  assert.equal(tasaEn(pagina, "2026-09-01"), 9.9);
  assert.equal(tasaEn(pagina, "2025-12-28"), null, "otro año");
  assert.equal(tasaEn(pagina, "2026-12-30"), null, "todavía no publicada");
  assert.equal(tasaEn(pagina, "2026-12-29"), null, "sin un número");
  assert.equal(tasaEn(pagina, "2026-12-31"), null, "cero no es una tasa");
  assert.equal(tasaEn("<html>En mantenimiento</html>", "2026-12-28"), null);
});

test("evidencia del BCB: solo vale con su fecha y su valor", () => {
  const e = evidenciaBcb("2026-12-28", 11.68);
  assert.equal(e, "Página del BCB: tipo de cambio oficial de 11,68 el 28/12/2026");
  assert.equal(evidenciaAjena(e, "2026-12-28", 11.68), false);
  assert.equal(evidenciaAjena(e, "2026-12-23", 11.68), true, "otra fecha");
  assert.equal(evidenciaAjena(e, "2026-12-28", 11.86), true, "otro valor");
  assert.equal(evidenciaAjena("Comunicado 12/2026", "2026-12-23", 11.7), false, "la escrita a mano no se toca");
});

test("tasaOficial: recuerda lo leído, y un fallo no se repite en cada pantalla", async (t) => {
  let veces = 0;
  let responde = async () => new Response(pagina);
  t.mock.method(globalThis, "fetch", () => { veces++; return responde(); });
  t.mock.method(console, "error", () => {});
  t.mock.timers.enable({ apis: ["Date"], now: 1 });
  assert.equal(await tasaOficial("2026-12-28"), 11.68);
  assert.equal(await tasaOficial("2026-12-23"), 11.67, "otra fecha sale de la misma página");
  assert.equal(await tasaOficial("2026-12-28"), 11.68);
  assert.equal(await tasaOficial("2026-12-30"), null, "recién leída: no se repite");
  assert.equal(veces, 1);
  t.mock.timers.tick(60_001);
  assert.equal(await tasaOficial("2026-12-28"), 11.68, "lo leído dura media hora");
  assert.equal(veces, 1);
  assert.equal(await tasaOficial("2026-12-30"), null, "una fecha que no está se vuelve a buscar al minuto");
  assert.equal(veces, 2);
  responde = async () => { throw new Error("sin red"); };
  t.mock.timers.tick(1_800_001);
  assert.equal(await tasaOficial("2026-12-28"), null);
  assert.equal(await tasaOficial("2026-12-23"), null);
  assert.equal(veces, 3, "un fallo no se repite en cada pantalla");
  responde = async () => new Response(pagina);
  t.mock.timers.tick(60_001);
  assert.equal(await tasaOficial("2026-12-23"), 11.67, "al minuto se reintenta");
});
