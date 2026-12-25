import assert from "node:assert/strict";
import { test } from "node:test";
import { notaAnterior, unirSeccion, type Emitido, type Seccion } from "./eeff.ts";
import { hojasEeff } from "./eeff-excel.ts";

const sec = (total: number, codigo?: string): Seccion => ({ total, grupos: codigo ? [{ nombre: "Grupo", total, rubros: [{ nombre: "Rubro", total, cuentas: [{ codigo, nombre: "Cuenta", plan: "v1", total, contrario: false }] }] }] : [] });
const act = { entradas: 0, salidas: 0, neto: 0 };
const e: Emitido = {
  gestion: 2026, numero: 2, org: "Org", firmante: "Persona Ficticia", matricula: "M-1", aprobada_en: "", emitida_en: "", reemplazada_por: null,
  estados: {
    corte: "2026-12-31", desde: "2026-01-01", vacio: false, inicio_libro: null, cerrada: false, activo: sec(650, "1110101"), pasivo: sec(0), patrimonio: { ...sec(650), registrado: 0, resultado_gestion: 650, resultado_anterior: 0 },
    ingresos: sec(1200, "4110101"), costos: sec(0), gastos: sec(550, "6110101"), excedente: 650, pasivo_patrimonio: 650, cuadra: true,
    avisos: { sin_rubro: 0, contrarios: 0, rubros_en_dos_grupos: 0, mezclan: 0, cambio_plan: false, reversiones_anteriores: 0, pendientes: { cantidad: 0, atascadas: 0 } },
  },
  flujo: { corte: "2026-12-31", desde: "2026-01-01", inicial: 0, variacion: 750, final: 750, cuadra: true, operacion: { entradas: 1200, salidas: 450, neto: 750 }, inversion: act, financiamiento: act, cambio: act },
  patrimonio: { corte: "2026-12-31", desde: "2026-01-01", inicial: 0, resultado: 650, cierre: 0, otros: 0, final: 650 },
  notas: [{ id: "1", numero: 1, estado: "general", titulo: "Naturaleza", texto: "=1+1" }],
};
type Celda = { value: unknown; type: unknown };
const valores = (filas: unknown[]) => filas.map((f) => (f as Celda[]).map((c) => c.value));

test("una hoja por estado, con el total, la cuenta y quién firma", () => {
  const hs = hojasEeff(e);
  assert.deepEqual(hs.map((h) => h.nombre), ["Balance", "Resultados", "Flujo de efectivo", "Patrimonio", "Notas"]);
  const balance = valores(hs[0].filas);
  assert.ok(balance.some((f) => f[0] === "1110101" && f[2] === 650));
  assert.ok(balance.some((f) => f[1] === "Total pasivo y patrimonio" && f[2] === 650));
  assert.ok(valores(hs[1].filas).some((f) => f[1] === "Excedente" && f[2] === 650));
  assert.match(String(balance[3][0]), /versión 2 · Firma: Persona Ficticia, matrícula M-1/);
});

test("sin notas no hay hoja de notas; una reemplazada lo dice; un texto con = no es fórmula", () => {
  assert.equal(hojasEeff({ ...e, notas: [] }).length, 4);
  assert.match(String(valores(hojasEeff({ ...e, reemplazada_por: 3 })[0].filas)[3][0]), /REEMPLAZADA por la versión 3/);
  const celda = hojasEeff(e)[4].filas.flat().find((c) => (c as Celda | null)?.value === "=1+1") as Celda;
  assert.equal(celda.type, String);
});

const anterior = { version: 1, patrimonio: { ...e.patrimonio, corte: "2025-12-31", final: 100 }, flujo: { ...e.flujo, corte: "2025-12-31" },
  estados: { ...e.estados, corte: "2025-12-31", desde: "2025-01-01", inicio_libro: "2025-03-02", activo: sec(100, "1110102"), patrimonio: { ...e.estados.patrimonio, ...sec(0), total: 100, resultado_gestion: 100 },
    ingresos: sec(100, "4110101"), gastos: sec(0), excedente: 100, pasivo_patrimonio: 100 } };

test("unir dos años: por grupo y rubro, «null» donde no existe y cada columna suma su total", () => {
  const cta = (codigo: string, total: number, plan = "v1") => ({ codigo, nombre: `Cuenta ${codigo}`, plan, total, contrario: false });
  const a: Seccion = { total: 0.3, grupos: [{ nombre: "Disponible", total: 0.3, rubros: [{ nombre: "Caja", total: 0.1, cuentas: [cta("11", 0.1)] }, { nombre: "Banco", total: 0.2, cuentas: [cta("12", 0.2)] }] }] };
  const b: Seccion = { total: 12, grupos: [
    { nombre: "DISPONIBLE", total: 5, rubros: [{ nombre: "Caja", total: 5, cuentas: [cta("11", 2, "v0"), cta("11", 3)] }] },
    { total: 7, rubros: [{ nombre: "Sin rubro", total: 7, cuentas: [cta("19", 7)] }] }] };
  const u = unirSeccion(a, b);
  assert.deepEqual(u.map((g) => [g.nombre, g.cifras]), [["Disponible", [0.3, 5]], [undefined, [null, 7]]]);
  assert.deepEqual(u[0].rubros.map((r) => [r.nombre, r.cifras]), [["Caja", [0.1, 5]], ["Banco", [0.2, null]]]);
  assert.deepEqual(u[0].rubros[0].cuentas.map((c) => c.cifras), [[0.1, 5]]); // la misma cuenta en dos versiones del plan
  for (const [i, s] of [a, b].entries()) assert.equal(u.reduce((t, g) => t + Math.round((g.cifras[i] ?? 0) * 100), 0), Math.round(s.total * 100));
  assert.equal(unirSeccion(b)[0].rubros[0].cuentas.length, 2); // de un solo año se ven como hoy
  const soloAntes: Seccion = { total: 1, grupos: [{ nombre: "Antes", total: 1, rubros: [{ nombre: "Viejo", total: 1, cuentas: [cta("10", 1)] }] }] };
  assert.deepEqual(unirSeccion(a, soloAntes).map((g) => g.nombre), ["Antes", "Disponible"]); // por código, no al final
});

test("con la gestión anterior: dos columnas, «—» donde falta y de dónde salen", () => {
  const balance = valores(hojasEeff({ ...e, anterior })[0].filas);
  assert.ok(balance.some((f) => f[1] === "Concepto" && f[2] === "2026" && f[3] === "2025"));
  assert.ok(balance.some((f) => f[0] === "1110101" && f[2] === 650 && f[3] === "—"));
  assert.ok(balance.some((f) => f[0] === "1110102" && f[2] === "—" && f[3] === 100));
  assert.ok(balance.some((f) => f[1] === "Total activo" && f[2] === 650 && f[3] === 100));
  assert.equal(balance.at(-1)![0], "Las cifras de 2025 son las de los estados emitidos, versión 1. El libro de 2025 empieza el 02/03/2025.");
  // Solo se dice si el libro empezó dentro de ese año.
  for (const inicio_libro of ["2024-05-01", "2026-03-02"]) assert.equal(notaAnterior({ ...anterior, estados: { ...anterior.estados, inicio_libro } }), "Las cifras de 2025 son las de los estados emitidos, versión 1.");
  assert.equal(balance[1][0], "Balance General (Estado de Situación Financiera)");
  assert.ok(hojasEeff({ ...e, anterior }).every((h) => h.nombre.length <= 31));
});
