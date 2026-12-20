import test from "node:test";
import assert from "node:assert/strict";
import { borrarPendiente, guardarPendiente, leerPendiente, LLAVE_PENDIENTE, type Almacen, type Pendiente } from "./egreso-pendiente.ts";
import { VACIA } from "./egresos-entrada.ts";

const mem = () => {
  const m = new Map<string, string>();
  return { m, a: { getItem: (k) => m.get(k) ?? null, setItem: (k, v) => void m.set(k, v), removeItem: (k) => void m.delete(k) } as Almacen };
};
const p: Pendiente = {
  usuario: "u1", clave: "56780a4f-947d-46c3-8d8a-2c05262b1b99", aceptado: true, persona: { nombre: "Ana", codigo: "S-001" },
  entrada: { ...VACIA, caja: "ING", concepto: "MATERIAL", importe: "10", glosa: "g", respaldo: "r", beneficiario: "Ana" },
};

test("se guarda y se lee tal cual, para el mismo usuario", () => {
  const { a } = mem();
  guardarPendiente(a, p);
  assert.deepEqual(leerPendiente(a, "u1"), p);
});

test("de otro usuario: no se devuelve y se borra", () => {
  const { a, m } = mem();
  guardarPendiente(a, p);
  assert.equal(leerPendiente(a, "u2"), null);
  assert.equal(m.size, 0);
});

test("dañado o con forma inesperada: null y se borra", () => {
  for (const crudo of ["{", "null", "[]", JSON.stringify({ ...p, clave: "x" }), JSON.stringify({ ...p, aceptado: "si" }), JSON.stringify({ ...p, entrada: { ...p.entrada, glosa: 5 } }), JSON.stringify({ ...p, persona: { nombre: 1 } })]) {
    const { a, m } = mem();
    m.set(LLAVE_PENDIENTE, crudo);
    assert.equal(leerPendiente(a, "u1"), null, crudo);
    assert.equal(m.size, 0, crudo);
  }
});

test("sin almacén o con un almacén que falla: no rompe", () => {
  const roto: Almacen = { getItem: () => { throw new Error("x"); }, setItem: () => { throw new Error("x"); }, removeItem: () => { throw new Error("x"); } };
  for (const a of [null, roto]) {
    guardarPendiente(a, p);
    assert.equal(leerPendiente(a, "u1"), null);
    borrarPendiente(a);
  }
});

test("borrar deja el almacén vacío", () => {
  const { a, m } = mem();
  guardarPendiente(a, p);
  borrarPendiente(a);
  assert.equal(m.size, 0);
});
