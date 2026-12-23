import { test } from "node:test";
import assert from "node:assert/strict";
import { fechaDeHoja, importeDeHoja, leerApertura, MAX_FILAS, PLANTILLA } from "./apertura-csv.ts";

test("importes como los escribe Excel; lo ambiguo o inválido pasa tal cual para que la base lo rechace", () => {
  for (const [v, r] of [["1.234,50", "1234.50"], ["1,234.50", "1234.50"], ["1234,5", "1234.5"], ["1.500", "1500"], ["1234.50", "1234.50"],
    ["10.005", "10005"], ["1.234.567,8", "1234567.8"], ["0.500", "0.500"], ["0.005", "0.005"], ["1,234", "1,234"], ["-5", "-5"], ["Bs 10", "Bs 10"], ["10.0055", "10.0055"]]) assert.equal(importeDeHoja(v), r, v);
  assert.equal(fechaDeHoja("1/2/2027"), "2027-02-01");
  assert.equal(fechaDeHoja("31-12-2026"), "2026-12-31");
  assert.equal(fechaDeHoja("2027-01-31"), "2027-01-31");
  assert.equal(fechaDeHoja("pronto"), "pronto");
  assert.equal(fechaDeHoja("31/13/2026"), "31/13/2026");
  assert.equal(fechaDeHoja("31/02/2027"), "31/02/2027");
});

test("lee la hoja con sep=, BOM y filas vacías, con el número de fila que se ve en Excel", () => {
  const r = leerApertura("\uFEFFsep=;\r\nTipo;Codigo;Persona;Debe;Haber;Dolares;Vencimiento;Detalle;;\r\ncaja;ING;;1.000,50;;;;\r\n;;;;;;;\r\ndeuda;15;S-001;20;;;5/3/2027;préstamo;;\r\n");
  assert.deepEqual(r.errores, []);
  assert.deepEqual(r.filas, [
    { fila: 3, tipo: "caja", codigo: "ING", debe: "1000.50" },
    { fila: 5, tipo: "deuda", codigo: "15", persona: "S-001", debe: "20", vencimiento: "2027-03-05", detalle: "préstamo" },
  ]);
});

test("columnas en otro orden y con comas como separador", () => {
  assert.deepEqual(leerApertura('tipo,haber,persona\nahorro,"1.000,00",S-001\n').filas, [{ fila: 2, tipo: "ahorro", haber: "1000.00", persona: "S-001" }]);
});

test("el formato de los importes se decide por archivo: con punto decimal, «123.456» es ambiguo", () => {
  const cab = "tipo;codigo;debe;dolares\n";
  assert.equal(leerApertura(cab + "caja;ING;123.456;\ncaja;BN1;1.234,50;\n").filas[0].debe, "123456");
  for (const otra of ["caja;BN1;10.50;", "caja;BN1;1,234.5;", "caja;IUS;;7.25"]) {
    const r = leerApertura(cab + "caja;ING;123.456;\n" + otra + "\n");
    assert.deepEqual(r.errores.map((e) => e.slice(0, 7)), ["Fila 2:"], otra);
    assert.match(r.errores[0], /ambiguo/);
  }
  assert.equal(leerApertura(cab + "caja;ING;1.234.567;\ncaja;BN1;10.50;\n").filas[0].debe, "1234567");
  // Un punto con decimales fuera de las columnas de importe no cambia el formato.
  assert.deepEqual(leerApertura("tipo;detalle;debe\ncuenta;1.5;123.456\n").errores, []);
});

test("rechaza el archivo que no es la plantilla", () => {
  for (const t of ["", "codigo;debe\n1;2", "tipo;importe\ncaja;1", "tipo;tipo\ncaja;caja", "tipo;codigo\n", 'tipo;detalle\ncaja;"abc', "tipo;codigo\ncaja;\uFFFD"]) {
    const r = leerApertura(t);
    assert.equal(r.filas.length, 0, t);
    assert.equal(r.errores.length, 1, t);
  }
});

test("errores por fila: columnas de más, fórmulas y celdas largas", () => {
  const r = leerApertura(`tipo;codigo;detalle\ncaja;ING;=1+1\ncaja;ING;a;b\ncaja;ING;${"x".repeat(201)}\n`);
  assert.deepEqual(r.errores.map((e) => e.slice(0, 7)), ["Fila 2:", "Fila 3:", "Fila 4:"]);
});

test("tope de filas y plantilla legible", () => {
  assert.equal(leerApertura("tipo\n" + "caja\n".repeat(MAX_FILAS)).errores.length, 0);
  assert.match(leerApertura("tipo\n" + "caja\n".repeat(MAX_FILAS + 1)).errores[0], /hasta 200/);
  const p = leerApertura(PLANTILLA);
  assert.deepEqual(p.errores, []);
  assert.deepEqual(p.filas.map((f) => f.tipo), ["cuenta", "caja", "ahorro", "deuda"]);
  assert.ok(p.filas.every((f) => !f.debe && !f.haber && !f.dolares), "sin importes: la plantilla sin llenar no registra nada");
});
