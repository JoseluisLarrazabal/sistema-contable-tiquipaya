import assert from "node:assert/strict";
import { test } from "node:test";
import type { Emitido, Seccion } from "./eeff.ts";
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
