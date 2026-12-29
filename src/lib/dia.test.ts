import assert from "node:assert/strict";
import { test } from "node:test";
import { conSigno, rotulo, rutaFila, type Fila } from "./dia.ts";

test("el signo se ve y el cero no lo lleva", () => {
  assert.equal(conSigno(900), "+900,00");
  assert.equal(conSigno(-1500.5), "-1.500,50");
  assert.equal(conSigno(0), "0,00");
});

const fila = (mas: Partial<Fila>): Fila => ({ grupo: "cobros", texto: "Letrero", general: 0, ahorro: 0, total: 10, ...mas });

test("cada renglón abre lo más preciso que hay", () => {
  assert.equal(rutaFila(fila({ operacion_id: "o1", caja_id: "c1" }), "2027-06-01"), "/recibos?n=o1");
  assert.equal(rutaFila(fila({ caja_id: "c1" }), "2027-06-01"), "/caja?fecha=2027-06-01&caja=c1");
  assert.equal(rutaFila(fila({ concepto: true, texto: "Hoja de ruta" }), "2027-06-01"), "/contabilidad?desde=2027-06-01&hasta=2027-06-01&tipo=ingreso&buscar=Hoja+de+ruta");
  assert.equal(rutaFila(fila({}), "2027-06-01"), "/contabilidad?desde=2027-06-01&hasta=2027-06-01");
});

test("en un rango los enlaces llevan las dos fechas", () => {
  assert.equal(rutaFila(fila({ caja_id: "c1" }), "2027-06-03", "2027-06-01"), "/caja?desde=2027-06-01&fecha=2027-06-03&caja=c1");
  assert.equal(rutaFila(fila({ concepto: true, texto: "Letrero" }), "2027-06-03", "2027-06-01"), "/contabilidad?desde=2027-06-01&hasta=2027-06-03&tipo=ingreso&buscar=Letrero");
  assert.equal(rutaFila(fila({}), "2027-06-03", "2027-06-01"), "/contabilidad?desde=2027-06-01&hasta=2027-06-03");
});

test("cobro y pago del mismo concepto se distinguen", () => {
  const venta = fila({ concepto: true, total: 50 });
  const compra = fila({ concepto: true, total: -200 });
  assert.equal(rotulo(venta, [venta, compra]), "Letrero (cobro)");
  assert.equal(rotulo(compra, [venta, compra]), "Letrero (pago)");
  assert.equal(rotulo(venta, [venta]), "Letrero");
});
