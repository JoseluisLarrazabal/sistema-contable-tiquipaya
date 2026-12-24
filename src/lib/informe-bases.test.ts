import assert from "node:assert/strict";
import { test } from "node:test";
import { atajosInforme, avisosInforme, deAhorro, entraSale, rubros, totalFondos, type Informe } from "./informe-bases.ts";
import { hojaDetalleBases, hojaResumenBases } from "./informe-bases-excel.ts";

const doc = (bs: number, glosa = "Cobro") => ({ fecha: "2026-11-03", asiento: 7, recibo: "HR 000123", persona: "Nora Vargas", glosa, fondo: "ADM", bs });
const d: Informe = {
  desde: "2026-11-01", hasta: "2026-12-23",
  total: { antes: 1000, ingresos: 300.3, egresos: 50, otros: -20, final: 1230.3, diferencia: 0 },
  cuentas: [
    { seccion: "ingresos", rubro: "Transporte", codigo: "4110101", nombre: "Hojas", bs: 100.1, entra: 100.1, sale: 0, docs: [doc(100.1, "=1+1")] },
    { seccion: "ingresos", rubro: "Aportes", codigo: "4120101", nombre: "Cuota", bs: 100.1, entra: 100.1, sale: 0, docs: [doc(100.1)] },
    { seccion: "ingresos", rubro: "Transporte", codigo: "4130101", nombre: "Frecuencias", bs: 100.1, entra: 100.1, sale: 0, docs: [doc(100.1)] },
    { seccion: "egresos", rubro: "Sin rubro", codigo: "6110101", nombre: "Oficina", bs: 50, entra: 50, sale: 0, docs: [doc(50)] },
    { seccion: "otros", rubro: "Ahorros", codigo: "2140101", nombre: "Ahorros", bs: -20, entra: 30, sale: 50, docs: [doc(30), doc(-50)] },
  ],
  fondos: [{ codigo: "ADM", nombre: "Administración", ingresos: 200.2, egresos: 50, resultado: 150.2 }, { codigo: null, nombre: "Sin fondo", ingresos: 100.1, egresos: 0, resultado: 100.1 }],
  cajas: [{ nombre: "Caja", moneda: "BOB", ahorro: false, antes: 900, final: 1150.3, antes_me: 0, final_me: 0 }, { nombre: "Ahorro", moneda: "BOB", ahorro: true, antes: 100, final: 80, antes_me: 0, final_me: 0 }],
  traspasos: [{ de: "Caja", a: "Banco", cantidad: 2, bs: 500 }],
  filas: 6, excede: false, devengadas: [], apertura_corregida: false, pendientes: { cantidad: 0, atascadas: 0, motivos: [], anuladas: 0 },
};
type Celda = { value: unknown; type?: unknown };
const plano = (h: { filas: unknown[] }) => h.filas.map((f) => (f as Celda[]).map((c) => c.value));

test("rubros: junta cuentas separadas del mismo rubro y suma en centavos", () => {
  assert.deepEqual(rubros(d, "ingresos").map((r) => [r.rubro, r.bs, r.cuentas.length]), [["Transporte", 200.2, 2], ["Aportes", 100.1, 1]]);
  assert.deepEqual(totalFondos(d), { ingresos: 300.3, egresos: 50, resultado: 250.3 });
  assert.equal(deAhorro(d), 80);
  assert.equal(entraSale("otros", rubros(d, "otros")[0]), "entró 30,00, salió 50,00");
  assert.equal(entraSale("ingresos", rubros(d, "ingresos")[0]), "");
});

test("avisos: solo cuando hay algo que saber", () => {
  assert.deepEqual(avisosInforme(d), []);
  assert.match(avisosInforme({ ...d, total: { ...d.total, diferencia: -0.01 } })[0], /^No cuadra/);
  assert.match(avisosInforme({ ...d, devengadas: ["Sueldos por pagar"] })[0], /pagos de Sueldos por pagar/);
  assert.match(avisosInforme({ ...d, apertura_corregida: true })[0], /^Los saldos de apertura/);
});

test("atajos: meses completos, también al cruzar el año", () => {
  const a = Object.fromEntries(atajosInforme("2027-01-15").map((x) => [x.etiqueta, `${x.desde} ${x.hasta}`]));
  assert.equal(a["Mes pasado"], "2026-12-01 2026-12-31");
  assert.equal(a["Últimos 2 meses"], "2026-11-01 2026-12-31");
  assert.equal(a["Últimos 3 meses"], "2026-10-01 2026-12-31");
  assert.equal(a["Este año"], "2027-01-01 2027-01-15");
});

test("Excel: el resumen y el detalle llevan los mismos totales y ningún texto es fórmula", () => {
  const r = plano(hojaResumenBases(d, "Sindicato")), t = plano(hojaDetalleBases(d, "Sindicato"));
  for (const [k, bs] of [["Total ingresos", 300.3], ["Total egresos", 50], ["Total de estos movimientos", -20]] as const) {
    assert.equal(r.find((f) => f[0] === k)?.[1], bs);
    assert.equal(t.find((f) => f[0] === k)?.[5], bs);
  }
  assert.equal(r.find((f) => f[0] === "Saldo al terminar")?.[1], 1230.3);
  const glosa = hojaDetalleBases(d, "Sindicato").filas.flat().find((c) => (c as Celda)?.value === "=1+1") as Celda;
  assert.equal(glosa.type, String);
});
