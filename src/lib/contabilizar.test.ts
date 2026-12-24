import { test } from "node:test";
import assert from "node:assert/strict";
import { contabilizarTodo, textoResumen, type Lote, type Resumen } from "./contabilizar.ts";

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

test("un lote que falla después de otros que guardaron devuelve lo hecho y el fallo, no lanza", async () => {
  let i = 0;
  const lote = async (): Promise<Lote> => { if (i++ === 0) return { procesadas: 200, contabilizadas: 200, pendientes: 300 }; throw new Error("Se cortó la conexión."); };
  assert.deepEqual(await contabilizarTodo(lote), { contabilizadas: 200, pendientes: 300, completo: false, fallo: "Se cortó la conexión." });
});

test("si falla el primer lote no se guardó nada: se lanza", async () => {
  await assert.rejects(contabilizarTodo(async () => { throw new Error("sin permiso"); }), /sin permiso/);
});

test("pendientes que ninguna llamada pudo tomar (otra sesión las tiene): se dice, no se manda a corregir un motivo", async () => {
  const g = guion([{ procesadas: 0, contabilizadas: 0, pendientes: 450 }]);
  assert.deepEqual(await contabilizarTodo(g.lote), { contabilizadas: 0, pendientes: 450, completo: true, ocupadas: "todas" });
  assert.equal(g.llamadas(), 1);
});

test("un lote que procesa menos de lo que podía: otra sesión tiene tomadas algunas, y lo dice aunque haya avance", async () => {
  const g = guion([{ procesadas: 100, contabilizadas: 100, pendientes: 50 }, { procesadas: 30, contabilizadas: 0, pendientes: 50 }]);
  assert.deepEqual(await contabilizarTodo(g.lote), { contabilizadas: 100, pendientes: 50, completo: true, ocupadas: "algunas" });
});

test("sin tomadas por otra sesión no aparece `ocupadas` (el lote procesa todo lo que había)", async () => {
  const g = guion([{ procesadas: 160, contabilizadas: 150, pendientes: 10 }, { procesadas: 10, contabilizadas: 0, pendientes: 10 }]);
  assert.deepEqual(await contabilizarTodo(g.lote), { contabilizadas: 150, pendientes: 10, completo: true });
});

const cobros = (n: number) => `${n} cobros`;
const R = (x: Partial<Resumen>): Resumen => ({ contabilizadas: 3, pendientes: 4, completo: true, ...x });

test("mensaje: con fallo dice cuántas quedaban antes del fallo y una sola instrucción", () => {
  const t = textoResumen(R({ completo: false, fallo: "Se cortó la conexión." }), cobros).ok;
  assert.equal(t, "Se contabilizaron 3 cobros. Quedaban 4 sin asiento antes del fallo («Se cortó la conexión.»). Vuelve a pulsar el botón para seguir.");
  assert.doesNotMatch(t, /motivo/);
});

test("mensaje: tomadas por otra sesión no manda a corregir un motivo; el caso mixto sí lo menciona", () => {
  assert.doesNotMatch(textoResumen(R({ ocupadas: "todas" }), cobros).ok, /motivo/);
  assert.match(textoResumen(R({ ocupadas: "todas" }), cobros).ok, /otra sesión las tiene tomadas/);
  const m = textoResumen(R({ ocupadas: "algunas" }), cobros).ok;
  assert.match(m, /otra sesión tiene tomadas algunas y otras no se pueden contabilizar todavía/);
  assert.match(m, /corrige la causa que dice el motivo/);
});

test("mensaje: sin pendientes, por tandas y atascadas", () => {
  assert.equal(textoResumen(R({ pendientes: 0 }), cobros).ok, "Listo: se contabilizaron 3 cobros. No queda nada sin asiento.");
  assert.match(textoResumen(R({ completo: false }), cobros).ok, /^Se contabilizaron 3 cobros\. Quedan 4 sin asiento\. Vuelve a pulsar el botón para seguir\.$/);
  assert.match(textoResumen(R({}), cobros).ok, /Quedan 4 sin asiento y no se pueden contabilizar todavía: corrige la causa/);
});
