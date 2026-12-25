import assert from "node:assert/strict";
import { test } from "node:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { entregarExcel } from "./descarga.ts";

const falso = (error: { code: string; message: string } | null) => {
  const pedidos: Record<string, unknown>[] = [];
  return { pedidos, cliente: { rpc: async (_: string, p: Record<string, unknown>) => (pedidos.push(p), { error }) } as unknown as SupabaseClient };
};

test("anota la descarga y entrega el archivo", async () => {
  const { pedidos, cliente } = falso(null);
  const r = await entregarExcel(cliente, Buffer.from("xlsx"), "kardex_2027.xlsx", "Ana\u200b Ficticia\u00ad ");
  assert.equal(r.status, 200);
  assert.equal(await r.text(), "xlsx");
  assert.equal(r.headers.get("Content-Disposition"), 'attachment; filename="kardex_2027.xlsx"');
  assert.deepEqual(pedidos, [{ p_archivo: "kardex_2027.xlsx", p_detalle: "Ana Ficticia" }]); // la base rechaza los caracteres invisibles
});

test("sin anotarla no hay archivo", async () => {
  const r = await entregarExcel(falso({ code: "42501", message: "x" }).cliente, Buffer.from("xlsx"), "a.xlsx", "");
  assert.equal(r.status, 500);
  assert.doesNotMatch(await r.text(), /xlsx/);
});
