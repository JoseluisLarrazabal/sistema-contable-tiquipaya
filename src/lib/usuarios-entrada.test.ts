import { test } from "node:test";
import assert from "node:assert/strict";
import { claveNueva, claveTemporal, correo, generarClave, Invalida, rolUsuario } from "./usuarios-entrada.ts";

const fd = (o: Record<string, string>) => Object.entries(o).reduce((f, [k, v]) => (f.set(k, v), f), new FormData());

test("correo: forma básica, en minúsculas y sin espacios alrededor", () => {
  assert.equal(correo(fd({ c: "  Ana.Perez@Ejemplo.com " }), "c"), "ana.perez@ejemplo.com");
  for (const m of ["", "ana", "ana@", "@x.com", "ana@x", "a b@x.com", "a@x.com,b@y.com", "a@x.com;b@y.com", "<a@x.com>", `${"a".repeat(250)}@x.com`])
    assert.throws(() => correo(fd({ c: m }), "c"), Invalida, m);
  assert.throws(() => correo(new FormData(), "c"), /obligatorio/);
});

test("rolUsuario solo acepta ADM, CON o AUX", () => {
  assert.equal(rolUsuario(fd({ r: "AUX" }), "r"), "AUX");
  for (const m of ["", "adm", "ADMIN", "constructor", "__proto__", "ADM,CON"]) assert.throws(() => rolUsuario(fd({ r: m }), "r"), Invalida, m);
});

test("claveTemporal: mínimo 10, máximo 72 bytes, sin recortar", () => {
  assert.equal(claveTemporal(fd({ p: "abcdefghij" }), "p"), "abcdefghij");
  assert.equal(claveTemporal(fd({ p: "abcdefghi " }), "p"), "abcdefghi "); // el espacio cuenta
  assert.throws(() => claveTemporal(fd({ p: "abcdefghi" }), "p"), /al menos 10/);
  assert.equal(claveTemporal(fd({ p: "         x" }), "p").length, 10); // 9 espacios + x: válida
});

test("claveTemporal rechaza lo demasiado largo, los controles y lo que no es texto", () => {
  assert.throws(() => claveTemporal(fd({ p: "a".repeat(73) }), "p"), /hasta 72/);
  assert.throws(() => claveTemporal(fd({ p: "ñ".repeat(37) }), "p"), /hasta 72/); // 74 bytes
  assert.throws(() => claveTemporal(fd({ p: "abcdefghij\nk" }), "p"), /no válidos/);
  const f = new FormData();
  f.set("p", new File(["abcdefghijkl"], "x.txt"));
  assert.throws(() => claveTemporal(f, "p"), /al menos/);
});

test("generarClave: largo pedido, alfabeto sin ambiguos y valores distintos", () => {
  const vistas = new Set<string>();
  for (let i = 0; i < 200; i++) {
    const c = generarClave();
    assert.equal(c.length, 16);
    assert.match(c, /^[a-km-zA-HJ-NP-Z2-9_-]+$/);
    vistas.add(c);
  }
  assert.equal(vistas.size, 200);
  assert.equal(generarClave(30).length, 30);
});

test("claveNueva: pide la actual, la nueva válida, repetida igual y distinta de la actual", () => {
  const ok = fd({ a: "actual-123456", n: "nueva-1234567", r: "nueva-1234567" });
  assert.deepEqual(claveNueva(ok, "a", "n", "r"), { actual: "actual-123456", nueva: "nueva-1234567" });
  assert.throws(() => claveNueva(fd({ a: "", n: "nueva-1234567", r: "nueva-1234567" }), "a", "n", "r"), /contraseña actual/);
  assert.throws(() => claveNueva(fd({ a: "x", n: "corta", r: "corta" }), "a", "n", "r"), /contraseña nueva debe tener al menos 10/);
  assert.throws(() => claveNueva(fd({ a: "x", n: "nueva-1234567", r: "otra-1234567" }), "a", "n", "r"), /no coinciden/);
  assert.throws(() => claveNueva(fd({ a: "igual-1234567", n: "igual-1234567", r: "igual-1234567" }), "a", "n", "r"), /distinta de la actual/);
});
