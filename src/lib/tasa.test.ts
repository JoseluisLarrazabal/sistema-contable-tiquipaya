import assert from "node:assert/strict";
import { test } from "node:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { tasaDelDia } from "./tasa.ts";

// Una base de mentira: la tasa guardada, lo que se le pidió y una falla opcional.
function mundo(guardada: number | null = null) {
  const m = { guardada, pedidas: [] as unknown[][], oficiales: 0, registros: [] as unknown[][], falla: null as { code: string; message: string } | null };
  const supabase = { rpc: async (n: string, a?: unknown) => {
    m.pedidas.push([n, a]);
    if (n === "mi_contexto") return { data: [{ org_id: "org-1" }], error: null };
    return m.falla ? { data: null, error: m.falla } : { data: { fecha: "2026-12-28", valor: m.guardada }, error: null };
  } } as unknown as SupabaseClient;
  const de = {
    oficial: async (): Promise<number | null> => { m.oficiales++; return 11.68; },
    registrar: async (...a: unknown[]) => { m.registros.push(a); m.guardada = a[2] as number; },
  };
  return { m, supabase, de };
}

test("con tasa registrada no consulta el BCB ni escribe", async () => {
  const { m, supabase, de } = mundo(11.5);
  assert.equal((await tasaDelDia(supabase, undefined, de)).data.valor, 11.5);
  assert.deepEqual([m.oficiales, m.registros.length, m.pedidas.length], [0, 0, 1]);
});

test("sin tasa: registra la oficial para la organización de la sesión y devuelve lo releído", async () => {
  const { m, supabase, de } = mundo();
  assert.equal((await tasaDelDia(supabase, "2026-12-28", de)).data.valor, 11.68);
  assert.deepEqual(m.registros, [["org-1", "2026-12-28", 11.68, "Página del BCB: tipo de cambio oficial de 11,68 el 28/12/2026"]]);
  assert.deepEqual(m.pedidas[0], ["tipo_cambio_del_dia", { p_fecha: "2026-12-28" }]);
});

test("BCB sin respuesta, registro que falla o base sin permiso: queda como falta, sin lanzar", async (t) => {
  t.mock.method(console, "error", () => {});
  const a = mundo();
  a.de.oficial = async () => null;
  assert.equal((await tasaDelDia(a.supabase, undefined, a.de)).data.valor, null);
  assert.equal(a.m.registros.length, 0);
  const b = mundo();
  b.de.registrar = async () => { throw new Error("sin red"); };
  assert.equal((await tasaDelDia(b.supabase, undefined, b.de)).data.valor, null);
  const c = mundo();
  c.m.falla = { code: "42501", message: "rol insuficiente" };
  assert.equal((await tasaDelDia(c.supabase, undefined, c.de)).error?.code, "42501");
  assert.deepEqual([c.m.oficiales, c.m.registros.length], [0, 0]);
});

test("sin la del día y sin BCB vale la última registrada, con su fecha", async () => {
  const { supabase, de } = mundo();
  de.oficial = async () => null;
  const con = { rpc: async (n: string, a?: unknown) => {
    const r = await supabase.rpc(n, a as never) as { data: Record<string, unknown>; error: null };
    return { ...r, data: { ...r.data, ultima: { fecha: "2026-12-27", valor: 11.6, fuente: "BCB" } } };
  } } as unknown as SupabaseClient;
  const { data } = await tasaDelDia(con, undefined, de);
  assert.deepEqual([data.valor, data.de, data.fecha], [11.6, "2026-12-27", "2026-12-28"]);
});
