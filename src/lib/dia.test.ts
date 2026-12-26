import assert from "node:assert/strict";
import { test } from "node:test";
import { conSigno, rutaFila } from "./dia.ts";

test("el signo se ve y el cero no lo lleva", () => {
  assert.equal(conSigno(900), "+900,00");
  assert.equal(conSigno(-1500.5), "-1.500,50");
  assert.equal(conSigno(0), "0,00");
});

test("cada renglón abre lo más preciso que hay", () => {
  assert.equal(rutaFila({ operacion_id: "o1", caja_id: "c1" }, "2027-06-01"), "/recibos?n=o1");
  assert.equal(rutaFila({ caja_id: "c1" }, "2027-06-01"), "/caja?fecha=2027-06-01&caja=c1");
  assert.equal(rutaFila({}, "2027-06-01"), "/contabilidad?desde=2027-06-01&hasta=2027-06-01");
});
