import { test } from "node:test";
import assert from "node:assert/strict";
import { CsvInvalido, leerCsv } from "./csv.ts";

test("coma y punto y coma, según el encabezado", () => {
  assert.deepEqual(leerCsv("a,b,c\n1,2,3"), [["a", "b", "c"], ["1", "2", "3"]]);
  assert.deepEqual(leerCsv("a;b;c\n1;2;3"), [["a", "b", "c"], ["1", "2", "3"]]);
  assert.deepEqual(leerCsv('a;b\n"x,y";2'), [["a", "b"], ["x,y", "2"]]); // la coma dentro de comillas no cuenta
});

test("BOM y fin de línea de Windows (y de Mac antiguo)", () => {
  assert.deepEqual(leerCsv("\uFEFFa;b\r\n1;2\r\n"), [["a", "b"], ["1", "2"]]);
  assert.deepEqual(leerCsv("a,b\r1,2"), [["a", "b"], ["1", "2"]]);
});

test("comillas: escapadas, con separador y con salto de línea dentro", () => {
  assert.deepEqual(leerCsv('a,b\n"di ""hola""","x\ny"'), [["a", "b"], ['di "hola"', "x\ny"]]);
  assert.deepEqual(leerCsv('a,b\n"",x'), [["a", "b"], ["", "x"]]);
});

test("celdas vacías, línea final sin salto y líneas en blanco", () => {
  assert.deepEqual(leerCsv("a,b,c\n1,,3,\n"), [["a", "b", "c"], ["1", "", "3", ""]]);
  assert.deepEqual(leerCsv("a\n\nb"), [["a"], [""], ["b"]]);
  assert.deepEqual(leerCsv(""), []);
});

test("una comilla en medio de una celda es texto", () => {
  assert.deepEqual(leerCsv('a,b\n5" tubo,x'), [["a", "b"], ['5" tubo', "x"]]);
});

test("comillas rotas: error con el número de registro", () => {
  assert.throws(() => leerCsv('a,b\n1,"sin cerrar\n3,4'), (e) => e instanceof CsvInvalido && e.fila === 2 && /nunca se cierran/.test(e.message));
  assert.throws(() => leerCsv('a,b\n"x"y,2'), (e) => e instanceof CsvInvalido && e.fila === 2 && /después de cerrar/.test(e.message));
});

test("lo no solicitado no revienta: muchas filas y una celda enorme", () => {
  const filas = leerCsv(Array.from({ length: 5000 }, (_, i) => `${i},x`).join("\r\n"));
  assert.equal(filas.length, 5000);
  assert.equal(leerCsv(`a\n${"z".repeat(300_000)}`)[1][0].length, 300_000);
});
