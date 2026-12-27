"use server";

import { crearAccion } from "@/lib/accion";
import { exigirRol } from "@/lib/sesion";
import { authAdmin } from "@/lib/supabase/admin";
import { claveTemporal, correo, Invalida, rolUsuario, uuid } from "@/lib/usuarios-entrada";
import { crearUsuario as altaUsuario, restablecerClave as nuevaClave } from "@/lib/usuarios-nucleo";

// Todo aquí es solo ADM: crearAccion llama a exigirRol("ADM") antes de leer nada del formulario. La base vuelve a exigirlo en cada RPC.
const accion = crearAccion("usuarios", "/configuracion", "ADM");

// Quien actúa no se cambia el rol ni se desactiva a sí mismo: se quedaría sin acceso a mitad de camino (la base solo evita dejar la org sin ADM).
async function ajeno(f: FormData, k: string, mensaje: string) {
  const id = uuid(f, k);
  if (id === (await exigirRol("ADM")).userId) throw new Invalida(mensaje);
  return id;
}

export const crearUsuario = accion(async (f, rpc) => ({
  ok: await altaUsuario(authAdmin(), rpc, { correo: correo(f, "correo"), clave: claveTemporal(f, "clave"), rol: rolUsuario(f, "rol") }),
}));

export const restablecerClave = accion(async (f, rpc) => ({
  ok: await nuevaClave(authAdmin(), rpc, { userId: await ajeno(f, "usuario", "Tu propia contraseña se cambia en «Cambiar mi contraseña» (bajo tu nombre): ahí se pide la actual."), clave: claveTemporal(f, "clave") }),
}));

export const cambiarRol = accion(async (f, rpc) => {
  const rol = rolUsuario(f, "rol");
  await rpc("asignar_rol", { p_user_id: await ajeno(f, "usuario", "No puedes cambiar tu propio rol: pídelo a otro administrador."), p_rol: rol });
  // Sirve también para reactivar: asignar_rol sobre quien no tiene membresía activa crea la nueva (la base comprueba que sea de esta organización).
  return { ok: "Rol asignado. Rige desde ya." };
});

export const guardarDatos = accion(async (f, rpc) => {
  // El formulario trae lo guardado: un campo vacío lo quita.
  const dato = (k: string) => String(f.get(k) ?? "");
  await rpc("guardar_nombre_usuario", { p_user_id: uuid(f, "usuario"), p_nombre: dato("nombre"), p_primer_apellido: dato("primer_apellido"), p_segundo_apellido: dato("segundo_apellido"), p_celular: dato("celular"), p_ci: dato("ci") });
  return { ok: "Datos guardados." };
});

export const guardarDatos = accion(async (f, rpc) => {
  await rpc("guardar_datos_usuario", {
    p_user_id: uuid(f, "usuario"),
    p_nombre: String(f.get("nombre") ?? ""),
    p_primer_apellido: String(f.get("primer_apellido") ?? "") || null,
    p_segundo_apellido: String(f.get("segundo_apellido") ?? "") || null,
    p_celular: String(f.get("celular") ?? "") || null,
    p_ci: String(f.get("ci") ?? "") || null,
  });
  return { ok: "Datos guardados." };
});

export const desactivarUsuario = accion(async (f, rpc) => {
  await rpc("desactivar_usuario", { p_user_id: await ajeno(f, "usuario", "No puedes desactivarte a ti mismo: pídelo a otro administrador.") });
  return { ok: "Usuario desactivado: ya no puede entrar ni usar el sistema." };
});
