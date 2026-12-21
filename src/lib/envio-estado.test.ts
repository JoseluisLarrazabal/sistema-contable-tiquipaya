import test from "node:test";
import assert from "node:assert/strict";
import { INICIAL, siguiente, type Estado, type Evento, type Hecho } from "./envio-estado.ts";

const hecho: Hecho = { operacion_id: "x", serie: "EG", numero: 1, total: 5, anulado: false };
const corre = (evs: Evento[], e: Estado = INICIAL) => evs.reduce(siguiente, e);
const falla = { texto: "t" };

test("envío con respuesta perdida: pendiente, consulta, y registrado", () => {
  const e = corre([{ t: "envia" }, { t: "sin_respuesta", falla }, { t: "consulta", consulta: "sin_respuesta" }, { t: "consultando" }, { t: "registrado", hecho }]);
  assert.deepEqual(e, { fase: "hecho", hecho });
});

test("«no registrado» limpia el aviso y solo entonces se puede descartar", () => {
  let e = corre([{ t: "envia" }, { t: "sin_respuesta", falla }]);
  assert.equal(siguiente(e, { t: "descarta" }), e, "revisando: no descarta");
  e = siguiente(e, { t: "consulta", consulta: "sin_respuesta" });
  assert.equal(siguiente(e, { t: "descarta" }), e, "sin respuesta: no descarta");
  e = siguiente(e, { t: "consulta", consulta: "no_registrado" });
  assert.deepEqual(e, { fase: "pendiente", consulta: "no_registrado", falla: null });
  assert.deepEqual(siguiente(e, { t: "descarta" }), INICIAL);
});

test("sin respuesta de la consulta conserva el aviso; «entrar» lo reemplaza", () => {
  let e = corre([{ t: "envia" }, { t: "sin_respuesta", falla }, { t: "consulta", consulta: "sin_respuesta" }]);
  assert.deepEqual(e, { fase: "pendiente", consulta: "sin_respuesta", falla });
  e = siguiente(e, { t: "consulta", consulta: "entrar", falla: { texto: "s", sesion: true } });
  assert.deepEqual(e, { fase: "pendiente", consulta: "entrar", falla: { texto: "s", sesion: true } });
});

test("reintentar desde pendiente pasa por «enviando» y puede volver a pendiente", () => {
  const e = corre([{ t: "envia" }, { t: "sin_respuesta", falla }, { t: "consulta", consulta: "no_registrado" }, { t: "envia" }, { t: "sin_respuesta", falla }]);
  assert.equal(e.fase, "pendiente");
  assert.equal(e.fase === "pendiente" && e.consulta, "revisando");
});

test("rechazo con recarga: bloqueado hasta «recargada»; editar limpia el error", () => {
  let e = corre([{ t: "envia" }, { t: "rechazado", falla: { texto: "f", campo: "fondo" }, recargando: true }]);
  assert.ok(e.fase === "edicion" && e.recargando && e.falla?.campo === "fondo");
  e = siguiente(e, { t: "recargada" });
  assert.ok(e.fase === "edicion" && !e.recargando && e.falla !== null);
  e = siguiente(e, { t: "edita" });
  assert.ok(e.fase === "edicion" && e.falla === null);
});

test("duplicado: aviso en edición sin error; «Revisar los datos» lo quita", () => {
  const previo = { serie: "EG", numero: 1, total: 1, creado_por_email: null };
  let e = corre([{ t: "envia" }, { t: "duplicado", previo }]);
  assert.ok(e.fase === "edicion" && e.dup === previo && e.falla === null);
  e = siguiente(e, { t: "descarta_aviso" });
  assert.ok(e.fase === "edicion" && e.dup === null);
});

test("eventos que no corresponden a la fase no hacen nada (sin estados imposibles)", () => {
  assert.equal(siguiente(INICIAL, { t: "consulta", consulta: "no_registrado" }), INICIAL);
  assert.deepEqual(siguiente(INICIAL, { t: "recargada" }), INICIAL);
  const fin = corre([{ t: "registrado", hecho }]);
  assert.equal(siguiente(fin, { t: "envia" }), fin);
  assert.equal(siguiente(fin, { t: "rechazado", falla }), fin);
  assert.equal(siguiente(fin, { t: "registrado", hecho: { ...hecho, numero: 2 } }), fin);
  const env = corre([{ t: "envia" }]);
  assert.equal(siguiente(env, { t: "edita" }), env);
  assert.deepEqual(siguiente(fin, { t: "nuevo" }), INICIAL);
});

test("pantalla nueva con un envío guardado arranca en pendiente, solo desde edición", () => {
  assert.deepEqual(siguiente(INICIAL, { t: "restaura", falla }), { fase: "pendiente", consulta: "revisando", falla });
  const env = corre([{ t: "envia" }]);
  assert.equal(siguiente(env, { t: "restaura", falla }), env);
});

test("error de validación del cliente: solo en edición, sin pasar por «enviando»", () => {
  const e = siguiente(INICIAL, { t: "falla", falla: { texto: "x", campo: "glosa" } });
  assert.ok(e.fase === "edicion" && e.falla?.campo === "glosa");
  const env = corre([{ t: "envia" }]);
  assert.equal(siguiente(env, { t: "falla", falla }), env);
});

test("anular lo recién registrado lo marca anulado; otro egreso o otra fase no cambian nada", () => {
  const e = corre([{ t: "registrado", hecho }]);
  assert.deepEqual(siguiente(e, { t: "anulado", id: hecho.operacion_id }), { fase: "hecho", hecho: { ...hecho, anulado: true } });
  assert.equal(siguiente(e, { t: "anulado", id: "otro" }), e);
  assert.equal(siguiente(INICIAL, { t: "anulado", id: hecho.operacion_id }), INICIAL);
});

test("en pendiente, el error de validación de «Reintentar» se muestra y la consulta sigue igual", () => {
  const e = corre([{ t: "envia" }, { t: "sin_respuesta", falla }, { t: "consulta", consulta: "no_registrado" }, { t: "falla", falla: { texto: "revisa" } }]);
  assert.deepEqual(e, { fase: "pendiente", consulta: "no_registrado", falla: { texto: "revisa" } });
});
