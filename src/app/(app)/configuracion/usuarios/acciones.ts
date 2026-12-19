"use server";

import { crearAccion } from "@/lib/accion";
import { exigirRol } from "@/lib/sesion";
import { authAdmin } from "@/lib/supabase/admin";
import { claveTemporal, correo, Invalida, rolUsuario, uuid } from "@/lib/usuarios-entrada";
import { crearUsuario as altaUsuario, restablecerClave as nuevaClave } from "@/lib/usuarios-nucleo";

// Todo aquí es solo ADM: crearAccion llama a exigirRol("ADM") antes de leer nada del formulario. La base vuelve a exigirlo en cada RPC.
const accion = crearAccion("usuarios", "/configuracion", "ADM");

// Quien actúa no se cambia el rol ni se desactiva a sí mismo: se quedaría sin acceso a mitad de camino (la base solo evita dejar la org sin ADM).
async function ajeno(f: FormData, k: string, que: string) {
  const id = uuid(f, k);
  if (id === (await exigirRol("ADM")).userId) throw new Invalida(`No puedes ${que} a ti mismo: pídelo a otro administrador.`);
  return id;
}

export const crearUsuario = accion(async (f, rpc) => ({
  ok: await altaUsuario(authAdmin(), rpc, { correo: correo(f, "correo"), clave: claveTemporal(f, "clave"), rol: rolUsuario(f, "rol") }),
}));

export const restablecerClave = accion(async (f, rpc) => ({
  ok: await nuevaClave(authAdmin(), rpc, { userId: uuid(f, "usuario"), clave: claveTemporal(f, "clave") }),
}));

export const cambiarRol = accion(async (f, rpc) => {
  const rol = rolUsuario(f, "rol");
  await rpc("asignar_rol", { p_user_id: await ajeno(f, "usuario", "cambiar el rol de"), p_rol: rol });
  return { ok: "Rol cambiado. Rige desde ya." };
});

export const desactivarUsuario = accion(async (f, rpc) => {
  await rpc("desactivar_usuario", { p_user_id: await ajeno(f, "usuario", "desactivar") });
  return { ok: "Usuario desactivado: ya no puede entrar ni usar el sistema." };
});

// No hay una RPC aparte: asignar_rol sobre quien no tiene membresía activa crea la nueva (la base comprueba que sea de esta organización).
export const reactivarUsuario = accion(async (f, rpc) => {
  await rpc("asignar_rol", { p_user_id: uuid(f, "usuario"), p_rol: rolUsuario(f, "rol") });
  return { ok: "Usuario reactivado." };
});
