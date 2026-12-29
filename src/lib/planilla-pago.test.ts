import { test } from "node:test";
import assert from "node:assert/strict";
import { entradaDePago, llavePago, pagarATodos, porGrupos, seguirSaldo, soloDeCuentas, type DocPago, type PorPagar } from "./planilla-pago.ts";
import { validarPago, type EntradaPago } from "./obligaciones-entrada.ts";
import { guardarPendiente, type Almacen } from "./envio-pendiente.ts";

const ID = (n: number) => `00000000-0000-4000-8000-00000000000${n}`;
const gente: PorPagar[] = [{ obligacion: ID(1), nombre: "Ana", saldo: 250000 }, { obligacion: ID(2), nombre: "Beto", saldo: 180050 }, { obligacion: ID(3), nombre: "Carla", saldo: 90000 }];
const almacen = (): Almacen & { datos: Map<string, string> } => {
  const datos = new Map<string, string>();
  return { datos, getItem: (k) => datos.get(k) ?? null, setItem: (k, v) => void datos.set(k, v), removeItem: (k) => void datos.delete(k) };
};
const doc = (n: number, anulado = false): DocPago => ({ operacion_id: ID(n), serie: "EG", numero: n, anulado });

// Una base de mentira: como la de verdad, la misma clave devuelve lo ya registrado.
function base(falla: Record<string, "servicio" | "corte-tras-guardar" | string> = {}) {
  const hechos = new Map<string, DocPago>(), envios: { clave: string; e: EntradaPago }[] = [];
  let n = 0, k = 0;
  return {
    hechos, envios,
    nuevaClave: () => ID(++k + 3),
    registrar: async (clave: string, e: EntradaPago) => {
      envios.push({ clave, e });
      const previo = hechos.get(clave);
      if (previo) return { ok: true as const, doc: previo };
      const f = falla[e.obligacion];
      if (f === "servicio") return { ok: false as const, motivo: "servicio" };
      if (f === "corte-tras-guardar") {
        hechos.set(clave, doc(++n));
        throw new Error("fetch failed");
      }
      if (f === "sesion") return { ok: false as const, motivo: "sesion" };
      if (f) return { ok: false as const, motivo: "negocio", mensaje: f };
      hechos.set(clave, doc(++n));
      return { ok: true as const, doc: hechos.get(clave)! };
    },
    consultar: async (clave: string) => ({ ok: true as const, doc: hechos.get(clave) ?? null }),
  };
}
const pagos = (lista: PorPagar[], caja = "CG", respaldo = "") => lista.map((p) => ({ ...p, entrada: entradaDePago(p, caja, respaldo) }));

test("la entrada de cada persona pasa la validación de Cuentas y lleva su saldo entero", () => {
  const e = entradaDePago(gente[1], "BG", " CH-12 ");
  assert.deepEqual([e.importe, e.respaldo, e.obligacion], ["1800,50", "CH-12", ID(2)]);
  const v = validarPago(e, { tipo: "pagar", moneda: "BOB", saldo: gente[1].saldo, monedaCaja: "BOB", hoy: "2026-12-29", banco: true });
  assert.equal(v.ok, true);
});

test("cada persona es un pago con su clave; lo que falla no detiene a los demás y dice por qué", async () => {
  const db = base({ [ID(2)]: "saldo insuficiente en la caja CG al 2026-12-29" }), a = almacen();
  const r = await pagarATodos({ pagos: pagos(gente), usuario: "u", almacen: a, ...db });
  assert.deepEqual(r.map((x) => x.estado), ["pagado", "fallo", "pagado"]);
  assert.equal(r[1].estado === "fallo" && r[1].motivo, "saldo insuficiente en la caja CG al 2026-12-29");
  assert.equal(new Set(db.envios.map((x) => x.clave)).size, 3);
  assert.equal(a.datos.size, 0); // nada quedó pendiente
});

test("respuesta perdida pero guardado: se consulta por la clave y cuenta como pagado", async () => {
  const db = base({ [ID(1)]: "corte-tras-guardar" }), a = almacen();
  const r = await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db });
  assert.equal(r[0].estado, "pagado");
  assert.equal(db.hechos.size, 1);
  assert.equal(a.datos.size, 0);
});

test("sin respuesta: la clave se conserva y el reintento no paga dos veces", async () => {
  const falla: Record<string, string> = { [ID(1)]: "servicio" };
  const db = base(falla), a = almacen();
  const uno = await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db });
  assert.equal(uno[0].estado, "sin_saber");
  assert.ok(a.datos.has(llavePago(ID(1))));
  delete falla[ID(1)];
  const dos = await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db });
  assert.equal(dos[0].estado, "pagado");
  assert.equal(db.envios[0].clave, db.envios[1].clave); // mismos datos = misma clave
});

test("el envío sin respuesta sí entró: no se vuelve a enviar aunque ahora se elija otra caja", async () => {
  const db = base(), a = almacen();
  let caido = true;
  const registrar = async (clave: string, e: EntradaPago) => {
    const r = await db.registrar(clave, e);
    if (caido) throw new Error("fetch failed");
    return r;
  };
  const consultar = async (clave: string) => (caido ? { ok: false as const, motivo: "servicio" } : db.consultar(clave));
  await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db, registrar, consultar });
  caido = false;
  const r = await pagarATodos({ pagos: pagos(gente.slice(0, 1), "BG", "CH-1"), usuario: "u", almacen: a, ...db, registrar, consultar });
  assert.equal(r[0].estado === "pagado" && r[0].antes, true);
  assert.equal(db.envios.length, 1);
});

test("otros datos tras un envío no registrado: clave nueva", async () => {
  const falla: Record<string, string> = { [ID(1)]: "servicio" };
  const db = base(falla), a = almacen();
  await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db });
  delete falla[ID(1)];
  await pagarATodos({ pagos: pagos(gente.slice(0, 1), "BG", "CH-1"), usuario: "u", almacen: a, ...db });
  assert.notEqual(db.envios[0].clave, db.envios[1].clave);
});

test("sin sesión no se sigue probando con los demás", async () => {
  const db = base({ [ID(2)]: "sesion" }), avance: number[] = [];
  const r = await pagarATodos({ pagos: pagos(gente), usuario: "u", almacen: almacen(), ...db, alAvanzar: (n) => avance.push(n) });
  assert.deepEqual(r.map((x) => x.estado), ["pagado", "fallo", "sin_intentar"]);
  assert.equal(db.envios.length, 2);
  assert.deepEqual(avance, [0, 1, 2]);
});

test("el importe propuesto sigue al saldo; lo escrito a mano y lo ya pagado no se tocan", () => {
  assert.equal(seguirSaldo("2500,00", 250000, 180050), "1800,50");
  assert.equal(seguirSaldo("100,00", 250000, 180050), "100,00");
  assert.equal(seguirSaldo("2500,00", 250000, 0), "2500,00");
});

test("se marca dónde venció la sesión, también en la última persona y al consultar", async () => {
  const ultimo = await pagarATodos({ pagos: pagos(gente), usuario: "u", almacen: almacen(), ...base({ [ID(3)]: "sesion" }) });
  assert.deepEqual(ultimo.map((x) => x.estado !== "pagado" && x.sesion), [false, false, true]);
  const rechazo = await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: almacen(), ...base({ [ID(1)]: "saldo insuficiente" }) });
  assert.equal(rechazo[0].estado !== "pagado" && rechazo[0].sesion, undefined);
  const consultar = async () => ({ ok: false as const, motivo: "sesion" });
  const a = almacen(), db = base({ [ID(1)]: "servicio" });
  const r = await pagarATodos({ pagos: pagos(gente.slice(0, 2)), usuario: "u", almacen: a, ...db, consultar });
  assert.deepEqual(r.map((x) => [x.estado, x.estado !== "pagado" && x.sesion]), [["sin_saber", true], ["sin_intentar", undefined]]);
  const luego = await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db, consultar });
  assert.equal(luego[0].estado !== "pagado" && luego[0].sesion, true);
});

test("la misma clave devuelve un recibo ya anulado: no cuenta como pagado", async () => {
  const a = almacen();
  const db = base({ [ID(1)]: "servicio" });
  await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db });
  const r = await pagarATodos({ pagos: pagos(gente.slice(0, 1)), usuario: "u", almacen: a, ...db, consultar: async () => ({ ok: true as const, doc: doc(1, true) }) });
  assert.equal(r[0].estado, "fallo");
  assert.equal(a.datos.size, 0);
});

test("un envío guardado en Cuentas con retención u otros datos no se manda ni se pisa", async () => {
  assert.equal(soloDeCuentas(entradaDePago(gente[0], "CG", "CH-1")), false);
  for (const k of ["ret_importe", "ret_cuenta", "ret_fondo", "ret_motivo", "nueva_fecha", "a_nombre_de", "glosa"] as const)
    assert.equal(soloDeCuentas({ ...entradaDePago(gente[0], "CG", ""), [k]: "x" }), true, k);
  for (const editable of [undefined, true as const]) {
    const db = base(), a = almacen();
    const guardado = { usuario: "u", clave: ID(9), entrada: { ...entradaDePago(gente[0], "CG", ""), ret_importe: "100" }, aceptado: false, persona: null, ...(editable && { editable }) };
    guardarPendiente(a, llavePago(ID(1)), guardado);
    const antes = a.datos.get(llavePago(ID(1)));
    const r = await pagarATodos({ pagos: pagos(gente.slice(0, 2)), usuario: "u", almacen: a, ...db });
    assert.deepEqual(r.map((x) => x.estado), ["fallo", "pagado"]);
    assert.equal(r[0].estado === "fallo" && r[0].enCuentas, true);
    assert.deepEqual(db.envios.map((x) => x.e.obligacion), [ID(2)]);
    assert.equal(a.datos.get(llavePago(ID(1))), antes);
  }
});

test("los recibos se imprimen en grupos de 60 como mucho", () => {
  assert.deepEqual(porGrupos(Array.from({ length: 61 }, (_, i) => i)).map((g) => g.length), [60, 1]);
  assert.deepEqual(porGrupos(Array.from({ length: 60 }, (_, i) => i)).map((g) => g.length), [60]);
  assert.deepEqual(porGrupos([]), []);
});
