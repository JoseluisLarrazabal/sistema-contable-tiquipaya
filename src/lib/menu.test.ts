import test from "node:test";
import assert from "node:assert/strict";
import { escribe, inicio, menuPara, ROLES, rutaActiva, type Rol } from "./menu.ts";

const nombres = (r: Parameters<typeof menuPara>[0]) => menuPara(r).map((i) => i.etiqueta);

test("AUX ve su ventanilla y la consulta de ahorros", () => {
  assert.deepEqual(nombres("AUX"), ["Cobrar", "Otros ingresos", "Vender material", "Cajas y arqueo", "Consulta de ahorros", "Arqueo de mi caja"]);
});

test("CON y ADM ven todas las pantallas", () => {
  assert.deepEqual(nombres("ADM"), ["Cobrar", "Otros ingresos", "Vender material", "Resumen", "Egresos", "Cajas y arqueo", "Recibos", "Ahorros", "CxC y CxP", "Materiales", "Socios y vehículos", "Kardex", "Reportes", "Contabilidad", "Fondos", "Plan de cuentas", "Bitácora", "Configuración"]);
  assert.deepEqual(nombres("CON"), nombres("ADM"));
});

test("SEC ve Ahorros y el arqueo de su caja", () => {
  assert.deepEqual(nombres("SEC"), ["Ahorros", "Consulta de ahorros", "Arqueo de mi caja"]);
});

test("VEN y FIS ven las pantallas de consulta; VEN tiene Cobrar solo si le habilitaron las hojas", () => {
  const consulta = ["Otros ingresos", "Egresos", "Cajas y arqueo", "Recibos", "Ahorros", "CxC y CxP", "Materiales", "Socios y vehículos", "Kardex", "Reportes", "Contabilidad", "Fondos", "Plan de cuentas", "Bitácora", "Configuración"];
  assert.deepEqual(nombres("VEN"), consulta);
  assert.deepEqual(menuPara("VEN", { hojas: true, ahorro: false }).map((i) => i.etiqueta), ["Cobrar", ...consulta]);
  assert.deepEqual(menuPara("VEN", { hojas: false, ahorro: true }).map((i) => i.etiqueta), consulta);
  assert.equal(inicio("VEN", { hojas: true, ahorro: false }), "/cobrar");
  assert.deepEqual(nombres("FIS"), consulta.filter((x) => x !== "Bitácora")); // CTO, 30-dic
});

test("quien pide una pantalla ajena va a la primera de su menú", () => {
  assert.deepEqual((Object.keys(ROLES) as Rol[]).map((r) => [r, inicio(r)]),
    [["AUX", "/cobrar"], ["SEC", "/ahorros"], ["VEN", "/ingresos"], ["FIS", "/ingresos"], ["CON", "/cobrar"], ["ADM", "/cobrar"]]);
});

test("solo CON y ADM cambian datos", () => {
  assert.deepEqual((Object.keys(ROLES) as Rol[]).filter(escribe), ["CON", "ADM"]);
});

test("una sola opción marcada: la de ruta más larga", () => {
  const m = menuPara("ADM");
  assert.equal(rutaActiva(m, "/fondos"), "/fondos");
  assert.equal(rutaActiva(m, "/contabilidad/asientos"), "/contabilidad");
  assert.equal(rutaActiva(m, "/caja/arqueo"), "/caja");
  assert.equal(rutaActiva(m, "/contabilidad-otra"), undefined);
});
