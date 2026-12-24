import test from "node:test";
import assert from "node:assert/strict";
import { escribe, inicio, menuPara, ROLES, type Rol } from "./menu.ts";

const nombres = (r: Parameters<typeof menuPara>[0]) => menuPara(r).map((i) => i.etiqueta);

test("AUX ve su ventanilla y Ahorros", () => {
  assert.deepEqual(nombres("AUX"), ["Cobrar", "Otros ingresos", "Vender material", "Recibos", "Ahorros", "Arqueo de mi caja"]);
});

test("CON ve lo mismo que ADM, Autorizaciones incluida", () => {
  assert.deepEqual(nombres("CON"), nombres("ADM"));
});

test("ADM ve todo y Autorizaciones va al final", () => {
  const n = nombres("ADM");
  assert.equal(n.length, 15);
  assert.equal(n.at(-1), "Autorizaciones");
});

test("solo Cobrar, Otros ingresos, Vender material, Materiales, Egresos, Cajas y arqueo, Ahorros, Cuentas, Socios y vehículos, Kardex, Reportes, Contabilidad y Configuración tienen ruta", () => {
  assert.deepEqual(menuPara("ADM").filter((i) => i.ruta).map((i) => i.etiqueta), ["Cobrar", "Otros ingresos", "Vender material", "Egresos", "Cajas y arqueo", "Ahorros", "Cuentas", "Materiales", "Socios y vehículos", "Kardex", "Reportes", "Contabilidad", "Configuración"]);
});

test("SEC ve Ahorros y el arqueo de su caja", () => {
  assert.deepEqual(nombres("SEC"), ["Ahorros", "Arqueo de mi caja"]);
});

test("VEN y FIS ven las pantallas de consulta, sin entradas vacías; VEN tiene Cobrar solo si le habilitaron las hojas", () => {
  const consulta = ["Otros ingresos", "Egresos", "Cajas y arqueo", "Ahorros", "Cuentas", "Materiales", "Socios y vehículos", "Kardex", "Reportes", "Contabilidad", "Configuración"];
  assert.deepEqual(nombres("VEN"), consulta);
  assert.deepEqual(menuPara("VEN", { hojas: true, ahorro: false }).map((i) => i.etiqueta), ["Cobrar", ...consulta]);
  assert.deepEqual(menuPara("VEN", { hojas: false, ahorro: true }).map((i) => i.etiqueta), consulta);
  assert.equal(inicio("VEN", { hojas: true, ahorro: false }), "/cobrar");
  assert.deepEqual(nombres("FIS"), consulta);
});

test("quien pide una pantalla ajena va a la primera de su menú", () => {
  assert.deepEqual((Object.keys(ROLES) as Rol[]).map((r) => [r, inicio(r)]),
    [["AUX", "/cobrar"], ["SEC", "/ahorros"], ["VEN", "/ingresos"], ["FIS", "/ingresos"], ["CON", "/cobrar"], ["ADM", "/cobrar"]]);
});

test("solo CON y ADM cambian datos", () => {
  assert.deepEqual((Object.keys(ROLES) as Rol[]).filter(escribe), ["CON", "ADM"]);
});
