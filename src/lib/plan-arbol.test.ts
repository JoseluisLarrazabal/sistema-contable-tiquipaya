import test from "node:test";
import assert from "node:assert/strict";
import { alternarPlegado, armarArbol, avisosPlan, buscarEnArbol, conPuntos, filasVisibles, type NodoPlan, panelPuesto, resta } from "./plan-arbol.ts";

const c = (codigo: string, nombre: string, x: Partial<NodoPlan> = {}): NodoPlan => ({
  id: codigo, codigo, nombre, nivel: [1, 2, 3, 5, 7].indexOf(codigo.length) + 1, naturaleza: "deudora", clase: "activo", imputable: codigo.length === 7,
  requiere_auxiliar: false, moneda: "BOB", rubro_eeff: null, activa: true, saldo: 0, usos: null, personas: null, ...x,
});
const PLAN = [
  c("1120101", "Cuentas por cobrar socios", { personas: "todos" }), c("1", "ACTIVO"), c("11", "Activo corriente"), c("112", "Derechos de cobro"),
  c("11201", "Por cobrar a socios"), c("1110101", "Caja general"), c("111", "Disponible"), c("11101", "Caja"), c("1110102", "Caja vieja", { activa: false }),
];
const codigos = (l: { codigo: string }[]) => l.map((x) => x.codigo);

test("el código se muestra con puntos según su nivel", () => {
  assert.deepEqual(["1", "11", "111", "11101", "1110101"].map(conPuntos), ["1", "1.1", "1.1.1", "1.1.1.01", "1.1.1.01.01"]);
});

test("el árbol sale en orden de código, con lo que contiene a cada cuenta", () => {
  const f = armarArbol(PLAN);
  assert.deepEqual(codigos(f), ["1", "11", "111", "11101", "1110101", "1110102", "112", "11201", "1120101"]);
  assert.deepEqual(f.find((x) => x.codigo === "1110101")!.padres, ["1", "11", "111", "11101"]);
  assert.deepEqual(codigos(f.filter((x) => x.rama)), ["1", "11", "111", "11101", "112", "11201"]);
});

test("se busca por código con o sin puntos, o por nombre sin tildes", () => {
  const f = armarArbol(PLAN);
  assert.deepEqual(codigos(buscarEnArbol(f, "1.1.1.01").halladas), ["11101", "1110101", "1110102"]);
  assert.deepEqual(codigos(buscarEnArbol(f, "11101").halladas), ["11101", "1110101", "1110102"]);
  assert.deepEqual(codigos(buscarEnArbol(f, "cája gen").halladas), ["1110101"]);
});

test("el código de una persona lleva a su cuenta y a ella", () => {
  const r = buscarEnArbol(armarArbol(PLAN), "1.1.2.01.01-0007");
  assert.deepEqual(codigos(r.halladas), ["1120101"]);
  assert.equal(r.persona, "1120101-0007");
  assert.deepEqual(buscarEnArbol(armarArbol(PLAN), "1110101-0007").halladas, [], "una cuenta sin personas no tiene esos códigos");
  const sinNumero = buscarEnArbol(armarArbol(PLAN), "1120101-");
  assert.deepEqual([codigos(sinNumero.halladas), sinNumero.persona], [["1120101"], undefined], "con el guion y sin número no se pide nada");
});

test("lo hallado se ve con las ramas que lo contienen y las apagadas solo si se piden", () => {
  const f = armarArbol(PLAN);
  const sin = filasVisibles(f, "caja vieja", false);
  assert.deepEqual([codigos(sin.filas), sin.halladas, sin.ocultas], [[], 0, 1]);
  assert.deepEqual(codigos(filasVisibles(f, "caja vieja", true).filas), ["1", "11", "111", "11101", "1110102"]);
  assert.equal(filasVisibles(f, "", false).filas.length, 8);
});

test("los avisos salen solo cuando pasa lo que dicen", () => {
  assert.deepEqual(avisosPlan({ fuera: null, dos_gestiones: false }), []);
  const a = avisosPlan({ fuera: { codigos: "1110109, 5120101", total: 1234.5 }, dos_gestiones: true });
  assert.match(a[0], /1110109, 5120101.*Bs 1\.234,50/);
  assert.match(a[1], /gestión anterior/);
});

test("resta: la naturaleza contraria a la de su clase, no un código fijo", () => {
  assert.equal(resta({ clase: "activo", naturaleza: "acreedora" }), true);
  assert.equal(resta({ clase: "patrimonio", naturaleza: "deudora" }), true);
  assert.equal(resta({ clase: "activo", naturaleza: "deudora" }), false);
  assert.equal(resta({ clase: "pasivo", naturaleza: "acreedora" }), false);
});

test("con los cambios cerrados se quita su panel; el de personas y lo que manda la búsqueda se quedan", () => {
  const cambiar = { id: "11101", que: "cambiar" as const }, personas = { id: "11201", que: "personas" as const };
  assert.equal(panelPuesto(cambiar, false), null);
  assert.equal(panelPuesto(cambiar, true), cambiar);
  assert.equal(panelPuesto(personas, false), personas);
  assert.equal(panelPuesto(undefined, false), undefined);
});

test("la flecha pliega y despliega; con el panel de cambios encima, solo deja a la vista", () => {
  const abierta = new Set<string>(), plegada = new Set(["11101"]);
  assert.deepEqual([...alternarPlegado(abierta, "11101", false)], ["11101"]);
  assert.deepEqual([...alternarPlegado(plegada, "11101", false)], []);
  assert.deepEqual([...alternarPlegado(abierta, "11101", true)], []);
  assert.deepEqual([...alternarPlegado(plegada, "11101", true)], []);
  assert.deepEqual([...plegada], ["11101"], "no cambia el conjunto que recibe");
});
