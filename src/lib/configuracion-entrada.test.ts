import { test } from "node:test";
import assert from "node:assert/strict";
import { anioGestion, codigo, codigoSerie, cuenta, desdeFondo, Invalida, moneda, numeroInicial, tipoCaja } from "./configuracion-entrada.ts";

const fd = (o: Record<string, string>) => Object.entries(o).reduce((f, [k, v]) => (f.set(k, v), f), new FormData());

test("anioGestion: primera gestión solo el año en curso o el anterior; la casilla confirma el año", () => {
  const hoy = "2026-12-18";
  const g = (anio: string, ultimo: number | null, confirmo = anio) => anioGestion(fd({ a: anio, confirmo }), "a", ultimo, hoy);
  assert.equal(g("2026", null), 2026);
  assert.equal(g("2025", null), 2025);
  for (const m of ["2062", "2024", "2027"]) assert.throws(() => g(m, null), /primera gestión/, m);
  for (const m of ["", "26", "20x6", "2026.5"]) assert.throws(() => g(m, null), /cuatro cifras/, m);
  assert.equal(g("2027", 2026), 2027);
  assert.throws(() => g("2028", 2027), /hasta la gestión 2027/);
  assert.throws(() => g("2062", 2026), /hasta la gestión 2027/);
  assert.throws(() => g("2026", null, ""), /casilla/);
  assert.throws(() => g("2026", null, "2025"), /casilla/); // confirmó otro año
});

test("codigoSerie solo acepta las series conocidas", () => {
  assert.equal(codigoSerie(fd({ s: "HR" }), "s"), "HR");
  assert.throws(() => codigoSerie(fd({ s: "XX" }), "s"), Invalida);
  assert.throws(() => codigoSerie(fd({ s: "constructor" }), "s"), Invalida);
});

test("numeroInicial: dos veces igual y confirmado", () => {
  assert.equal(numeroInicial(fd({ n: "18705", n2: "18705", confirmo: "si" }), "n"), 18705);
  assert.equal(numeroInicial(fd({ n: "0", n2: "0", confirmo: "si" }), "n"), 0);
  assert.throws(() => numeroInicial(fd({ n: "18705", n2: "18075", confirmo: "si" }), "n"), /no coinciden/);
  assert.throws(() => numeroInicial(fd({ n: "18705", n2: "18705" }), "n"), /casilla/);
  assert.throws(() => numeroInicial(fd({ n: "-1", n2: "-1", confirmo: "si" }), "n"), /cifras/);
  assert.throws(() => numeroInicial(fd({ n: "1.5", n2: "1.5", confirmo: "si" }), "n"), /cifras/);
  assert.throws(() => numeroInicial(fd({ n: "100000000", n2: "100000000", confirmo: "si" }), "n"), /cifras/);
  assert.throws(() => numeroInicial(fd({ n: "", n2: "", confirmo: "si" }), "n"), /cifras/);
});

test("codigo: alfanumérico sin espacios, máximo 20", () => {
  assert.equal(codigo(fd({ c: "CAJA-1" }), "c"), "CAJA-1");
  assert.throws(() => codigo(fd({ c: "CAJA 1" }), "c"), /sin espacios/);
  assert.throws(() => codigo(fd({ c: "x".repeat(21) }), "c"), /máximo/);
  assert.throws(() => codigo(fd({}), "c"), /obligatorio/);
});

test("tipoCaja, moneda y cuenta", () => {
  assert.equal(tipoCaja(fd({ t: "ahorro" }), "t"), "ahorro");
  assert.throws(() => tipoCaja(fd({ t: "otra" }), "t"), Invalida);
  assert.throws(() => tipoCaja(fd({ t: "toString" }), "t"), Invalida);
  assert.equal(moneda(fd({ m: "USD" }), "m"), "USD");
  assert.throws(() => moneda(fd({ m: "EUR" }), "m"), Invalida);
  assert.equal(cuenta(fd({ c: "11101" }), "c"), "11101");
  assert.throws(() => cuenta(fd({ c: "1110" }), "c"), /dígitos/);
  assert.throws(() => cuenta(fd({ c: "11a" }), "c"), /dígitos/);
});

test("desdeFondo: vacío es hoy y nunca futura", () => {
  assert.equal(desdeFondo(fd({}), "d", "2026-12-21"), "2026-12-21");
  assert.equal(desdeFondo(fd({ d: "2026-01-01" }), "d", "2026-12-21"), "2026-01-01");
  assert.throws(() => desdeFondo(fd({ d: "2027-01-01" }), "d", "2026-12-21"), /futura/);
});
