import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const archivos = (d: string): string[] => readdirSync(d).flatMap((n) => (statSync(join(d, n)).isDirectory() ? archivos(join(d, n)) : [join(d, n)]));

test("la clave de servicio solo aparece en src/lib/supabase/admin.ts, que es server-only", () => {
  const usan = archivos("src").filter((f) => !f.endsWith(".test.ts") && /process\.env[.[]\s*["']?SUPABASE_SERVICE_ROLE/.test(readFileSync(f, "utf8")));
  assert.deepEqual(usan, [join("src", "lib", "supabase", "admin.ts")]);
  assert.match(readFileSync(usan[0], "utf8"), /^import "server-only";/);
});

test("nada con 'use client' importa el módulo de la clave", () => {
  for (const f of archivos("src").filter((f) => /\.tsx?$/.test(f))) {
    const t = readFileSync(f, "utf8");
    if (/^["']use client["']/.test(t)) assert.doesNotMatch(t, /supabase\/admin/, f);
  }
});

test("solo las Server Actions de usuarios y del plan, la tasa del día y el registro de errores importan el módulo de la clave", () => {
  const importan = archivos("src").filter((f) => !f.endsWith(".test.ts") && f !== join("src", "lib", "supabase", "admin.ts") && /supabase\/admin["']/.test(readFileSync(f, "utf8"))).sort();
  assert.deepEqual(importan, [
    join("src", "app", "(app)", "configuracion", "usuarios", "acciones.ts"),
    join("src", "app", "(app)", "configuracion", "usuarios", "page.tsx"),
    join("src", "app", "(app)", "plan", "acciones.ts"),
    join("src", "app", "errores-navegador", "route.ts"),
    join("src", "instrumentation.ts"),
    join("src", "lib", "tasa.ts"),
  ]);
});
