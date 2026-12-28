import assert from "node:assert/strict";
import { test } from "node:test";
import { tasaEn } from "./bcb.ts";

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
