import test from "node:test";
import assert from "node:assert/strict";
import { leerFiltros, nombreRol, rutaBitacora, textoCambio } from "./bitacora.ts";

const ID = "0a1b2c3d-0000-4000-8000-00000000000a";

test("los filtros de la URL: lo que no sirve se avisa o se ignora, no llega a la base", () => {
  assert.deepEqual(leerFiltros({}), { filtros: { modulo: undefined }, errores: [] });
  assert.deepEqual(leerFiltros({ m: "Socios y vehículos", u: ID.toUpperCase(), desde: "2026-12-01", hasta: "2026-12-21", antes: "55" }).filtros,
    { modulo: "Socios y vehículos", usuario: ID, desde: "2026-12-01", hasta: "2026-12-21", antes: 55 });
  const mal = leerFiltros({ u: "x", desde: "2026-02-30", antes: "-1" });
  assert.equal(mal.errores.length, 2);
  assert.deepEqual([mal.filtros.usuario, mal.filtros.desde, mal.filtros.antes], [undefined, undefined, undefined]);
});

test("el enlace a la página siguiente conserva los filtros", () => {
  assert.equal(rutaBitacora({}), "/configuracion/bitacora");
  assert.equal(rutaBitacora({ modulo: "Cajas y recibos", antes: 10 }), "/configuracion/bitacora?m=Cajas+y+recibos&antes=10");
});

test("cambios y roles en palabras", () => {
  assert.equal(textoCambio("Modificó", { campo: "Nombre", antes: "A", despues: null }), "antes A, ahora vacío");
  assert.equal(textoCambio("Eliminó", { campo: "Nombre", antes: "A", despues: null }), "A");
  assert.equal(nombreRol("CON"), "Contabilidad");
  assert.equal(nombreRol(null), null);
});
