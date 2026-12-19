import { test } from "node:test";
import assert from "node:assert/strict";
import { contabilizarTodo, type Lote } from "./contabilizar.ts";

const guion = (l: Lote[]) => { let i = 0; const llamadas = () => i; return { lote: async () => l[Math.min(i++, l.length - 1)], llamadas }; };

test("sigue mientras haya avance y para en cero pendientes", async () => {
  const g = guion([{ procesadas: 200, contabilizadas: 200, pendientes: 150 }, { procesadas: 150, contabilizadas: 150, pendientes: 0 }]);
  assert.deepEqual(await contabilizarTodo(g.lote), { contabilizadas: 350, pendientes: 0, completo: true });
  assert.equal(g.llamadas(), 2);
});

test("sin avance y pendientes <= lote: atascado, se para de inmediato", async () => {
  const g = guion([{ procesadas: 5, contabilizadas: 0, pendientes: 5 }]);
  assert.deepEqual(await contabilizarTodo(g.lote), { contabilizadas: 0, pendientes: 5, completo: true });
  assert.equal(g.llamadas(), 1);
});

test("sin avance con más pendientes que el lote: recorre ceil(pendientes/lote) lotes seguidos antes de rendirse", async () => {
  const g = guion([{ procesadas: 200, contabilizadas: 0, pendientes: 450 }]);
  assert.deepEqual(await contabilizarTodo(g.lote), { contabilizadas: 0, pendientes: 450, completo: true });
  assert.equal(g.llamadas(), 3);
});

test("un avance reinicia la cuenta; el tope por petición deja completo en false", async () => {
  const g = guion([{ procesadas: 200, contabilizadas: 0, pendientes: 450 }, { procesadas: 200, contabilizadas: 10, pendientes: 440 }]);
  const r = await contabilizarTodo(g.lote, 200, 5);
  assert.deepEqual(r, { contabilizadas: 40, pendientes: 440, completo: false });
});
