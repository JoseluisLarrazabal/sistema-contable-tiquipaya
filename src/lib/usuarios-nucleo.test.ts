import { test } from "node:test";
import assert from "node:assert/strict";
import { abrirPlanConClave, cambiarClavePropia, crearUsuario, restablecerClave, SIN_CLAVE, type AuthAdmin, type Propia, type Resp, type Rpc } from "./usuarios-nucleo.ts";
import { Invalida } from "./usuarios-entrada.ts";

const U1 = "11111111-1111-1111-1111-111111111111";
const U2 = "22222222-2222-2222-2222-222222222222";
function doble(o: Partial<AuthAdmin> = {}) {
  const llamadas: string[] = [];
  const admin: AuthAdmin = {
    crear: async (c) => (llamadas.push(`crear ${c}`), { id: U1 }),
    borrar: async (id) => (llamadas.push(`borrar ${id}`), "ok"),
    cambiarClave: async (id) => (llamadas.push(`clave ${id}`), "ok"),
    ...o,
  };
  return { admin, llamadas };
}
const rpcOk = (llamadas: string[], lista: unknown[] = []): Rpc => async (n, a) => {
  llamadas.push(`rpc ${n} ${JSON.stringify(a)}`);
  return n === "listar_usuarios" ? lista : null;
};
const e = { correo: "ana@ejemplo.com", clave: "temporal-1234", rol: "CON" };

test("sin clave de servicio no se toca nada y el mensaje es claro", async () => {
  const ll: string[] = [];
  await assert.rejects(() => crearUsuario(null, rpcOk(ll), e), (x) => x instanceof Invalida && x.message === SIN_CLAVE);
  await assert.rejects(() => restablecerClave(null, rpcOk(ll), { userId: U1, clave: e.clave }), Invalida);
  assert.deepEqual(ll, []);
});

test("alta correcta: crea en Auth y asigna el rol; la contraseña no va a la RPC ni al mensaje", async () => {
  const { admin, llamadas } = doble();
  const msg = await crearUsuario(admin, rpcOk(llamadas), e);
  assert.deepEqual(llamadas, ["crear ana@ejemplo.com", `rpc asignar_rol {"p_user_id":"${U1}","p_rol":"CON"}`]);
  assert.ok(!msg.includes(e.clave) && !llamadas.join().includes(e.clave));
});

test("correo ya existente: mensaje claro, sin asignar rol ni borrar nada", async () => {
  const { admin, llamadas } = doble({ crear: async () => ({ error: "existe" }) });
  await assert.rejects(() => crearUsuario(admin, rpcOk(llamadas), e), /Ya existe una cuenta con ese correo/);
  assert.deepEqual(llamadas, []);
});

test("asignar_rol falla: se borra la cuenta recién creada y se devuelve el error de la base", async () => {
  const { admin, llamadas } = doble();
  const rpc: Rpc = async () => { throw new Invalida("rol insuficiente"); };
  await assert.rejects(() => crearUsuario(admin, rpc, e), /rol insuficiente/);
  assert.deepEqual(llamadas, ["crear ana@ejemplo.com", `borrar ${U1}`]);
});

test("asignar_rol falla y no se puede borrar: se avisa con el correo y se deja registro sin datos secretos", async () => {
  const { admin } = doble({ borrar: async () => "incierto" });
  const reg: string[] = [];
  await assert.rejects(() => crearUsuario(admin, async () => { throw new Error("x"); }, e, (m) => reg.push(m)), /ana@ejemplo\.com[\s\S]*sin rol/);
  assert.equal(reg.length, 1);
  assert.ok(reg[0].includes(U1) && !reg[0].includes(e.clave));
});

test("Auth sin respuesta clara al crear: no se asigna rol", async () => {
  const { admin, llamadas } = doble({ crear: async () => ({ error: "incierto" }) });
  await assert.rejects(() => crearUsuario(admin, rpcOk(llamadas), e), /No se pudo confirmar/);
  assert.deepEqual(llamadas, []);
});

const lista = [{ user_id: U1, correo: "ana@ejemplo.com", rol: "CON", activo: true, alta: "", desactivado_at: null },
  { user_id: U2, correo: "baja@ejemplo.com", rol: "AUX", activo: false, alta: "", desactivado_at: "x" }];

test("restablecer: solo usuarios activos de la lista de la propia organización", async () => {
  const { admin, llamadas } = doble();
  await assert.rejects(() => restablecerClave(admin, rpcOk(llamadas, lista), { userId: "33333333-3333-3333-3333-333333333333", clave: e.clave }), /no está activo/);
  await assert.rejects(() => restablecerClave(admin, rpcOk(llamadas, lista), { userId: U2, clave: e.clave }), /no está activo/);
  assert.ok(!llamadas.some((l) => l.startsWith("clave")), "no se tocó Auth");
});

test("restablecer: deja constancia antes de cambiar y registra el intento si Auth falla", async () => {
  const a = doble();
  await restablecerClave(a.admin, rpcOk(a.llamadas, lista), { userId: U1, clave: e.clave });
  assert.deepEqual(a.llamadas.slice(1), [`rpc registrar_clave_usuario {"p_user_id":"${U1}","p_exito":true}`, `clave ${U1}`]);
  assert.ok(!a.llamadas.join().includes(e.clave));
  const b = doble({ cambiarClave: async () => "rechazo" });
  await assert.rejects(() => restablecerClave(b.admin, rpcOk(b.llamadas, lista), { userId: U1, clave: e.clave }), /rechazó la contraseña/);
  assert.match(b.llamadas.at(-1)!, /"p_exito":false/);
});

test("restablecer con la respuesta perdida: resultado incierto, sin «No se cambió nada» y sin registrar FALLIDO", async () => {
  const { admin, llamadas } = doble({ cambiarClave: async () => "incierto" });
  await assert.rejects(() => restablecerClave(admin, rpcOk(llamadas, lista), { userId: U1, clave: e.clave }), (x) => x instanceof Invalida && /No se pudo confirmar/.test(x.message) && !/No se cambió nada/.test(x.message) && /vuelve a restablecer/i.test(x.message));
  assert.ok(!llamadas.some((l) => l.includes('"p_exito":false')), "no se registró FALLIDO");
});

test("alta con la respuesta perdida: mensaje propio, sin pedir asignar rol", async () => {
  const { admin, llamadas } = doble({ crear: async () => ({ error: "incierto" }) });
  await assert.rejects(() => crearUsuario(admin, rpcOk(llamadas), e), (x) => x instanceof Invalida && /No se pudo confirmar si se creó/.test(x.message) && /Recarga la página/.test(x.message));
  assert.deepEqual(llamadas, []);
});

test("alta rechazada por Auth (4xx que no es «ya existe»): mensaje claro", async () => {
  const { admin } = doble({ crear: async () => ({ error: "rechazo" }) });
  await assert.rejects(() => crearUsuario(admin, rpcOk([]), e), /rechazó el correo o la contraseña/);
});

test("alta: si asignar_rol pierde la respuesta y no se puede borrar, el mensaje manda a recargar la página", async () => {
  const { admin } = doble({ borrar: async () => "rechazo" });
  await assert.rejects(() => crearUsuario(admin, async () => { throw new Error("fetch failed"); }, e, () => {}), /Recarga la página/);
});

test("el mensaje de correo existente avisa del caso de cuenta a medias", async () => {
  const { admin } = doble({ crear: async () => ({ error: "existe" }) });
  await assert.rejects(() => crearUsuario(admin, rpcOk([]), e), /soporte/);
});

function propia(o: Partial<Propia> = {}) {
  const ll: string[] = [];
  const p: Propia = {
    verificar: async () => (ll.push("verificar"), "ok"),
    actualizar: async () => (ll.push("actualizar"), "ok"),
    cerrarOtras: async () => { ll.push("cerrarOtras"); },
    ...o,
  };
  const rpc: Rpc = async (n, a) => (ll.push(`rpc ${n} ${JSON.stringify(a)}`), null);
  return { p, rpc, ll };
}
const nuevaE = { actual: "actual-123456", nueva: "nueva-1234567" };

test("cambio propio correcto: verifica, deja constancia, actualiza y cierra las otras sesiones; sin la contraseña en la RPC", async () => {
  const { p, rpc, ll } = propia();
  const m = await cambiarClavePropia(p, rpc, nuevaE);
  assert.deepEqual(ll, ["rpc reservar_intento_clave {}", "verificar", 'rpc registrar_cambio_clave {"p_exito":true}', "actualizar", "cerrarOtras"]);
  assert.match(m, /cambiada/);
  assert.ok(!ll.join().includes("123456"));
});

test("cambio propio con la contraseña actual mala: no se actualiza y el intento ya quedó reservado", async () => {
  const { p, rpc, ll } = propia({ verificar: async () => "rechazo" as Resp });
  await assert.rejects(() => cambiarClavePropia(p, rpc, nuevaE), /actual no es correcta/);
  assert.deepEqual(ll, ["rpc reservar_intento_clave {}"]); // verificar está sustituido por el doble
});

test("si no se puede reservar el intento (tope o fallo), no se comprueba la contraseña ni se revela nada", async () => {
  const ll: string[] = [];
  const p: Propia = { verificar: async () => (ll.push("verificar"), "ok"), actualizar: async () => (ll.push("actualizar"), "ok"), cerrarOtras: async () => {} };
  const rpc: Rpc = async () => { throw new Invalida("demasiados intentos de cambiar la contraseña: espera una hora"); };
  await assert.rejects(() => cambiarClavePropia(p, rpc, nuevaE), /demasiados intentos/);
  assert.deepEqual(ll, []);
});

test("cambio propio: Auth rechaza la nueva (se registra) o responde con incertidumbre (no se afirma nada ni se cierran sesiones)", async () => {
  const a = propia({ actualizar: async () => "rechazo" as Resp });
  await assert.rejects(() => cambiarClavePropia(a.p, a.rpc, nuevaE), /No se cambió nada/);
  assert.match(a.ll.at(-1)!, /"p_exito":false/);
  const b = propia({ actualizar: async () => "incierto" as Resp });
  await assert.rejects(() => cambiarClavePropia(b.p, b.rpc, nuevaE), /No se pudo confirmar/);
  assert.ok(!b.ll.some((l) => l.includes('"p_exito":false') || l === "cerrarOtras"));
});

test("cambio propio: si falla el cierre de las otras sesiones, igual se informa el cambio", async () => {
  const { p, rpc } = propia({ cerrarOtras: async () => { throw new Error("x"); } });
  assert.match(await cambiarClavePropia(p, rpc, nuevaE), /cambiada/);
});

test("abrir el plan: solo se otorga con la contraseña comprobada", async () => {
  const caso = async (verificar: Resp, tope = false, da = true) => {
    const ll: string[] = [];
    const rpc: Rpc = async (n) => { ll.push(n); if (tope) throw new Invalida("demasiados intentos"); };
    const r = await abrirPlanConClave(async () => verificar, rpc, async () => (ll.push("otorgar"), da), "clave-123456").then(() => "abierto", (e: Error) => e.message);
    return { r, ll };
  };
  assert.deepEqual(await caso("ok"), { r: "abierto", ll: ["reservar_intento_clave", "otorgar"] });
  for (const [c, motivo] of [[await caso("rechazo"), /no es correcta/], [await caso("incierto"), /No se pudo comprobar/], [await caso("ok", true), /demasiados intentos/]] as const) {
    assert.match(c.r, motivo);
    assert.ok(!c.ll.includes("otorgar"));
  }
  assert.match((await caso("ok", false, false)).r, /No se pudieron abrir/);
});
