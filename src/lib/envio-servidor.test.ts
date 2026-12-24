import test from "node:test";
import assert from "node:assert/strict";
import { motivoDeRpc } from "./envio-servidor.ts";

test("un rechazo por rol es falta de permiso, no sesión terminada", () => {
  for (const message of ["rol insuficiente", "tu rol no está habilitado para registrar ahorro", "Tu rol no puede anular recibos.", "tu rol no imprime comprobantes de egreso", "solo puedes imprimir los ingresos que registraste tú"])
    assert.equal(motivoDeRpc({ code: "42501", message }), "permiso", message);
  assert.equal(motivoDeRpc({ code: "42501", message: "permission denied for function cobrar_hojas" }), "sesion");
  assert.equal(motivoDeRpc({ code: "PGRST301", message: "JWT expired" }), "sesion");
  assert.equal(motivoDeRpc({ code: "57014", message: "canceling statement" }), "servicio");
});
