import assert from "node:assert/strict";
import { test } from "node:test";
import { columnas, conQueHacer, haberTexto, hojaPlanilla, importeDe, mesesPlanilla, mesTexto, novedades, opcionesDeuda, tituloPlanilla, totalesPlanilla, type ResultadoLinea, boletaDensa } from "./planilla.ts";
import { tiempoServicio } from "./finiquito.ts";
import { mensajeDeError } from "./errores.ts";

const linea = (o: Partial<ResultadoLinea>): ResultadoLinea => ({ nombre: "Ana Prueba", documento: "1", cargo: "Auxiliar", ingreso: "2026-01-01", retiro: null, haber_basico: 3000, dias: 30, haber: 3000, conceptos: [], ganado: 3000, descuentos: 0, liquido: 3000, ...o });
const r = [
  linea({ conceptos: [{ clase: "ingreso", codigo: "HE", nombre: "Horas extra", importe: 100.1 }, { clase: "descuento", codigo: "ANT", nombre: "Anticipo", importe: 200.2, deuda: "CXC-1" }, { clase: "descuento", codigo: "ANT", nombre: "Anticipo", importe: 0.1 }], ganado: 3100.1, descuentos: 200.3, liquido: 2899.8 }),
  linea({ nombre: "=Beto", dias: 15, haber: 1500, ganado: 1500, liquido: 1500.2 }),
];

test("mesesPlanilla: el mes en curso primero y cruza el año", () => {
  assert.deepEqual(mesesPlanilla("2027-02-28", 4), ["2027-02-01", "2027-01-01", "2026-12-01", "2026-11-01"]);
  assert.equal(mesTexto("2026-12-01"), "diciembre de 2026");
  assert.equal(tituloPlanilla({ clase: "mensual", mes: "2026-12-01" }), "Sueldos de diciembre de 2026");
  assert.equal(tituloPlanilla({ clase: "aguinaldo", mes: "2026-12-01" }), "Aguinaldos de 2026");
});

test("columnas y totales: un concepto repetido se suma y no hay restos binarios", () => {
  assert.deepEqual(columnas(r, "descuento"), [{ codigo: "ANT", nombre: "Anticipo" }]);
  assert.equal(importeDe(r[0], "ANT"), 200.3);
  assert.deepEqual(totalesPlanilla(r), { haber: 4500, ganado: 4600.1, descuentos: 200.3, liquido: 4400 });
});

test("hojaPlanilla: todas las filas tienen las mismas columnas que el encabezado y el nombre queda como texto", () => {
  const h = hojaPlanilla({ clase: "mensual", mes: "2026-12-01", estado: "aprobada" }, r, "Sindicato");
  const cab = h.filas[4]!.length;
  assert.equal(cab, 12);
  assert.equal(h.anchos.length, cab);
  for (const f of h.filas.slice(4)) assert.equal(f!.length, cab);
  assert.deepEqual(h.filas[6]![1], { value: "=Beto", type: String });
  assert.equal((h.filas.at(-1)!.at(-1) as { value: number }).value, 4400);
});

test("novedades: ignora la fila vacía y señala la incompleta", () => {
  assert.deepEqual(novedades([{ concepto: "", importe: null, deuda: "", escrito: "" }, { concepto: "ANT", importe: 5050, deuda: "u", escrito: "50,5" }]), { ok: true, lista: [{ concepto: "ANT", importe: 50.5, obligacion_id: "u" }] });
  assert.equal(novedades([{ concepto: "ANT", importe: null, deuda: "", escrito: "x" }]).ok, false);
  assert.equal(novedades([{ concepto: "", importe: null, deuda: "u", escrito: "" }]).ok, false); // elegir solo la deuda no se pierde en silencio
  assert.equal(novedades([{ concepto: "", importe: 100, deuda: "", escrito: "1" }]).ok, false);
  assert.equal(novedades([{ concepto: "ANT", importe: 0, deuda: "", escrito: "0" }]).ok, false);
});

test("la deuda ya pagada sigue en la fila que la descontaba", () => {
  const d = { id: "a", codigo: "CXC-1", descripcion: null, saldo: 5 };
  assert.deepEqual(opcionesDeuda([d], "a").map((x) => x.id), ["a"]);
  assert.deepEqual(opcionesDeuda([d], "b").map((x) => x.id), ["a", "b"]);
  assert.deepEqual(opcionesDeuda([], "").length, 0);
});

test("el tiempo de servicio se lee en singular y plural", () => {
  assert.equal(tiempoServicio({ anios: 1, meses: 3, dias: 11 }), "1 año, 3 meses, 11 días");
});

test("haberTexto: un mes con dos haberes los muestra con sus días", () => {
  assert.equal(haberTexto(linea({})), "3.000,00");
  assert.equal(haberTexto(linea({ tramos: [{ desde: "2027-02-01", haber_basico: 3100, dias: 15 }, { desde: "2027-02-16", haber_basico: 3700, dias: 15 }] })), "3.100,00 (15 días) y 3.700,00 (15 días)");
});

test("conQueHacer: el periodo que no está abierto dice qué hacer; lo demás queda igual", () => {
  assert.equal(conQueHacer("el periodo de la fecha 31/01/2027 está cerrado"), "El mes de la fecha 31/01/2027 está cerrado. Reábrelo en Contabilidad, Cierre de mes, y repite.");
  assert.match(conQueHacer("el periodo de la fecha 31/01/2027 está en revisión"), /Vuelve a abrirlo en Contabilidad/);
  assert.equal(conQueHacer("Otra cosa."), "Otra cosa.");
  // Como llega de verdad: con la mayúscula y el punto que pone mensajeDeError.
  assert.equal(conQueHacer(mensajeDeError({ code: "P0001", message: "el periodo de la fecha 2027-01-31 está cerrado" }).mensaje),
    "El mes de la fecha 31/01/2027 está cerrado. Reábrelo en Contabilidad, Cierre de mes, y repite.");
});

test("boleta con letra chica: cuentan los renglones, los datos que se parten y un encabezado que no cabe junto al emblema", () => {
  const cuatro = "a\nb\nc\nd";
  for (const encabezado of [null, "a\nb", cuatro]) assert.deepEqual([7, 8].map((n) => boletaDensa(n, encabezado)), [false, true]);
  assert.deepEqual([6, 7].map((n) => boletaDensa(n, `${"x".repeat(70)}\nb\nc\nd`)), [false, true]);
  assert.equal(boletaDensa(6, cuatro, ["Elena Nombremuylargo Inventada de la Santisima Trinidad"]), true);
  assert.equal(boletaDensa(5, cuatro, ["Ana Ficticia Rojas", "Portero", "2,600.00"]), false);
});
