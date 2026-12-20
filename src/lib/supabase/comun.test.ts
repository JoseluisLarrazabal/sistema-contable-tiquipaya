import { test } from "node:test";
import assert from "node:assert/strict";
import { conPlazo, esSesionInvalida } from "./comun.ts";

test("sesión ausente o rechazada es anónimo", () => {
  assert.equal(esSesionInvalida({ name: "AuthSessionMissingError", status: 400 }), true);
  assert.equal(esSesionInvalida({ name: "AuthApiError", status: 401 }), true);
  assert.equal(esSesionInvalida({ name: "AuthApiError", status: 403 }), true);
});

test("caída de red o 5xx no es anónimo", () => {
  assert.equal(esSesionInvalida({ name: "AuthRetryableFetchError", status: 0 }), false);
  assert.equal(esSesionInvalida({ name: "AuthApiError", status: 503 }), false);
  assert.equal(esSesionInvalida({ name: "AuthUnknownError" }), false);
});

test("conPlazo deja pasar lo que responde a tiempo", async () => {
  assert.equal(await conPlazo(Promise.resolve(7)), 7);
});

test("clasificar: 4xx es rechazo; sin respuesta o 5xx es incierto", async () => {
  const { clasificar } = await import("./comun.ts");
  assert.equal(clasificar(null), "ok");
  assert.equal(clasificar({ status: 422 }), "rechazo");
  assert.equal(clasificar({ status: 0 }), "incierto");
  assert.equal(clasificar({ status: 503 }), "incierto");
  assert.equal(clasificar({}), "incierto");
});
