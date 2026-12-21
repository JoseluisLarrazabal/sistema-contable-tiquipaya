import { test } from "node:test";
import assert from "node:assert/strict";
import { soloElUltimo } from "./ultimo-pedido.ts";

test("la respuesta atrasada de un socio anterior no pisa la del actual", async () => {
  const ultimo = soloElUltimo();
  let soltarA!: (v: string) => void;
  const a = ultimo(() => new Promise<string>((ok) => (soltarA = ok)));
  const b = ultimo(async () => "B");
  assert.deepEqual(await b, { v: "B" });
  soltarA("A");
  assert.equal(await a, null);
});

test("un error atrasado se descarta; el del pedido vigente llega", async () => {
  const ultimo = soloElUltimo();
  let fallarA!: (e: Error) => void;
  const a = ultimo(() => new Promise<string>((_, no) => (fallarA = no)));
  await ultimo(async () => "B");
  fallarA(new Error("tarde"));
  assert.equal(await a, null);
  await assert.rejects(ultimo(async () => { throw new Error("vigente"); }), /vigente/);
});
