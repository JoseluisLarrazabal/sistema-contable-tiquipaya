import { test } from "node:test";
import assert from "node:assert/strict";
import { entero, fecha, Invalida, modalidad, placa, texto, tipoPersona, uuid, uuidOpcional, numeroMovil, minDesdeDerecho, placaRara, nombreRaro } from "./socios-entrada.ts";

const fd = (o: Record<string, string>) => Object.entries(o).reduce((f, [k, v]) => (f.set(k, v), f), new FormData());

test("uuid exige un uuid", () => {
  assert.equal(uuid(fd({ a: "11111111-2222-3333-4444-555555555555" }), "a"), "11111111-2222-3333-4444-555555555555");
  assert.throws(() => uuid(fd({ a: "x" }), "a"), Invalida);
  assert.throws(() => uuid(fd({}), "a"), Invalida);
});

test("fecha: vacía es null, real y no futura", () => {
  assert.equal(fecha(fd({ d: "" }), "d", "2026-12-15"), null);
  assert.equal(fecha(fd({ d: "2026-12-15" }), "d", "2026-12-15"), "2026-12-15");
  assert.throws(() => fecha(fd({ d: "2026-12-16" }), "d", "2026-12-15"), /futura/);
  assert.throws(() => fecha(fd({ d: "2026-02-30" }), "d", "2026-12-15"), /válida/);
});

test("derecho al trabajo: no empieza antes del lunes de la semana en curso", () => {
  assert.equal(minDesdeDerecho("2026-12-29"), "2026-12-28");
  assert.equal(minDesdeDerecho("2027-01-03"), "2026-12-28"); // domingo
  assert.equal(minDesdeDerecho("2027-01-04"), "2027-01-04");
});

test("texto acota largo y obligatoriedad", () => {
  assert.equal(texto(fd({ t: "  hola " }), "t", "T", 10), "hola");
  assert.equal(texto(fd({}), "t", "T", 10), null);
  assert.throws(() => texto(fd({}), "t", "T", 10, true), /obligatorio/);
  assert.throws(() => texto(fd({ t: "x".repeat(11) }), "t", "T", 10), /máximo/);
});

test("placa y modalidad", () => {
  assert.equal(placa(fd({ p: "4821 ktr" }), "p"), "4821 ktr");
  assert.throws(() => placa(fd({ p: "--" }), "p"), Invalida);
  assert.throws(() => placa(fd({ p: "AB" }), "p"), Invalida);
  assert.equal(modalidad(fd({ m: "volqueta" }), "m"), "volqueta");
  assert.throws(() => modalidad(fd({ m: "moto" }), "m"), Invalida);
});

test("tipoPersona solo acepta natural o juridica", () => {
  assert.equal(tipoPersona(fd({ t: "natural" }), "t"), "natural");
  assert.equal(tipoPersona(fd({ t: "juridica" }), "t"), "juridica");
  assert.throws(() => tipoPersona(fd({ t: "otra" }), "t"), Invalida);
  assert.throws(() => tipoPersona(fd({}), "t"), Invalida);
});

test("uuidOpcional: vacío o ausente es null; si hay, debe ser uuid", () => {
  assert.equal(uuidOpcional(fd({}), "a"), null);
  assert.equal(uuidOpcional(fd({ a: "  " }), "a"), null);
  assert.equal(uuidOpcional(fd({ a: "11111111-2222-3333-4444-555555555555" }), "a"), "11111111-2222-3333-4444-555555555555");
  assert.throws(() => uuidOpcional(fd({ a: "x" }), "a"), Invalida);
});

test("texto rechaza caracteres de control", () => {
  assert.throws(() => texto(fd({ t: "ho\u0000la" }), "t", "T", 10), /no válidos/);
  assert.throws(() => texto(fd({ t: "ho\u007fla" }), "t", "T", 10), /no válidos/);
  assert.throws(() => texto(fd({ t: "a\nb" }), "t", "T", 10), /no válidos/);
});

test("entero: solo dígitos y dentro del rango", () => {
  assert.equal(entero(fd({ n: "40" }), "n", "Hojas", 0, 52), 40);
  assert.equal(entero(fd({ n: "0" }), "n", "Hojas", 0, 52), 0);
  assert.throws(() => entero(fd({ n: "53" }), "n", "Hojas", 0, 52), /de 0 a 52/);
  assert.throws(() => entero(fd({ n: "4,5" }), "n", "Hojas", 0, 52), Invalida);
  assert.throws(() => entero(fd({ n: "-1" }), "n", "Hojas", 0, 52), Invalida);
  assert.throws(() => entero(fd({}), "n", "Hojas", 0, 52), Invalida);
});

test("número de móvil: 00, sin ceros delante, y los S en una sola forma", () => {
  const m = (v: string) => numeroMovil(fd({ nro_movil: v }));
  assert.deepEqual(["777", "00", "S11", "s 11", "S-11"].map(m), ["777", "00", "S11", "S11", "S11"]);
  assert.equal(m(" "), null);
  for (const v of ["0777", "0", "000", "S0", "S011", "T1", "11S", "1234567"]) assert.throws(() => m(v), Invalida, v);
});

test("placa rara: no son 3 o 4 números y 3 letras", () => {
  for (const v of ["4821KTR", "4821 ktr", "482-KTR", "KTR 4821", "1010KAX", "12AB3C4"]) assert.equal(placaRara(v), false, v);
  for (const v of ["ABC", "99999 ZZZZZ", "4821KT", "4821KTRA", "48213KTR", "48KTR", "4821", "4821KTÑ"]) assert.equal(placaRara(v), true, v);
});

test("nombre raro: números o símbolos", () => {
  for (const v of ["María de la Peña", "O'Brien Pérez-Soliz", "Juan C. Quispe", "D’Angelo"]) assert.equal(nombreRaro(v), false, v);
  for (const v of ["Juan 2", "Pedro (hijo)", "Ana/Beto", "PRUEBA ##"]) assert.equal(nombreRaro(v), true, v);
});
