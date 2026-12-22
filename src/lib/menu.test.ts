import test from "node:test";
import assert from "node:assert/strict";
import { menuPara } from "./menu.ts";

const nombres = (r: Parameters<typeof menuPara>[0]) => menuPara(r).map((i) => i.etiqueta);

test("AUX ve solo Cobrar, Otros ingresos, Vender material y Recibos", () => {
  assert.deepEqual(nombres("AUX"), ["Cobrar", "Otros ingresos", "Vender material", "Recibos"]);
});

test("CON ve lo de AUX más lo contable, sin Autorizaciones", () => {
  const n = nombres("CON");
  assert.equal(n.length, 13);
  assert.ok(n.includes("Configuración") && !n.includes("Autorizaciones"));
});

test("ADM ve todo y Autorizaciones va al final", () => {
  const n = nombres("ADM");
  assert.equal(n.length, 14);
  assert.equal(n.at(-1), "Autorizaciones");
});

test("solo Cobrar, Otros ingresos, Egresos, Cajas y arqueo, Ahorros, Cuentas, Socios y vehículos, Kardex, Reportes, Contabilidad y Configuración tienen ruta", () => {
  assert.deepEqual(menuPara("ADM").filter((i) => i.ruta).map((i) => i.etiqueta), ["Cobrar", "Otros ingresos", "Egresos", "Cajas y arqueo", "Ahorros", "Cuentas", "Socios y vehículos", "Kardex", "Reportes", "Contabilidad", "Configuración"]);
});
