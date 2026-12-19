import { test } from "node:test";
import assert from "node:assert/strict";
import { crearUsuario, restablecerClave, SIN_CLAVE, type AuthAdmin, type Rpc } from "./usuarios-nucleo.ts";
import { Invalida } from "./usuarios-entrada.ts";

const U1 = "11111111-1111-1111-1111-111111111111";
const U2 = "22222222-2222-2222-2222-222222222222";
function doble(o: Partial<AuthAdmin> = {}) {
  const llamadas: string[] = [];
  const admin: AuthAdmin = {
    crear: async (c) => (llamadas.push(`crear ${c}`), { id: U1 }),
    borrar: async (id) => (llamadas.push(`borrar ${id}`), true),
    cambiarClave: async (id) => (llamadas.push(`clave ${id}`), true),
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
  const { admin } = doble({ borrar: async () => false });
  const reg: string[] = [];
  await assert.rejects(() => crearUsuario(admin, async () => { throw new Error("x"); }, e, (m) => reg.push(m)), /ana@ejemplo\.com[\s\S]*sin rol/);
  assert.equal(reg.length, 1);
  assert.ok(reg[0].includes(U1) && !reg[0].includes(e.clave));
});

test("error inesperado de Auth: no se asigna rol", async () => {
  const { admin, llamadas } = doble({ crear: async () => ({ error: "otro" }) });
  await assert.rejects(() => crearUsuario(admin, rpcOk(llamadas), e), /auth/);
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
  const b = doble({ cambiarClave: async () => false });
  await assert.rejects(() => restablecerClave(b.admin, rpcOk(b.llamadas, lista), { userId: U1, clave: e.clave }), /No se pudo cambiar/);
  assert.match(b.llamadas.at(-1)!, /"p_exito":false/);
});
