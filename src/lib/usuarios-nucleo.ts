import { Invalida } from "./usuarios-entrada.ts";

// Lógica de alta y restablecimiento sin tocar red: el cliente de Auth y la RPC llegan como parámetros (los pone la Server Action).
// Así las compensaciones se prueban con dobles. El módulo que guarda la clave de servicio es src/lib/supabase/admin.ts.
export type Rpc = (nombre: string, args: Record<string, unknown>) => Promise<unknown>;
export type AuthAdmin = {
  crear(correo: string, clave: string): Promise<{ id: string } | { error: "existe" | "otro" }>;
  borrar(id: string): Promise<boolean>;
  cambiarClave(id: string, clave: string): Promise<boolean>;
};
export type Usuario = { user_id: string; correo: string; rol: string; activo: boolean; alta: string; desactivado_at: string | null };

export const SIN_CLAVE = "Crear usuarios y restablecer contraseñas no está habilitado: falta la clave de servicio (SUPABASE_SERVICE_ROLE_KEY) en el servidor. Avisa a soporte. Cambiar roles y desactivar usuarios sí funciona.";

// Si Auth crea la cuenta y asignar_rol falla, la cuenta queda sin rol y sin historial en la base: se borra. Si ni eso se logra, se avisa con el correo.
export async function crearUsuario(admin: AuthAdmin | null, rpc: Rpc, e: { correo: string; clave: string; rol: string }, registrar: (m: string) => void = console.error): Promise<string> {
  if (!admin) throw new Invalida(SIN_CLAVE);
  const r = await admin.crear(e.correo, e.clave);
  if ("error" in r) {
    if (r.error === "existe") throw new Invalida("Ya existe una cuenta con ese correo. Si es de alguien de aquí, búscalo en la lista; si no, usa otro correo. No se cambió nada.");
    throw new Error("auth: no se pudo crear la cuenta");
  }
  try {
    await rpc("asignar_rol", { p_user_id: r.id, p_rol: e.rol });
  } catch (err) {
    if (await admin.borrar(r.id)) throw err;
    registrar(`[usuarios] cuenta ${r.id} creada sin rol y no se pudo borrar`);
    throw new Invalida(`No se pudo confirmar el alta de ${e.correo}. Mira la lista: si aparece, ya está creado; si no aparece, avisa a soporte, porque la cuenta quedó sin rol.`);
  }
  return `Usuario ${e.correo} creado como ${e.rol}. Entrégale la contraseña temporal en persona.`;
}

// La pertenencia a la organización se comprueba con listar_usuarios (ADM, solo su org) antes de tocar Auth. La constancia en la bitácora va primero:
// si Auth falla se registra el intento fallido, y una contraseña cambiada nunca queda sin registro.
export async function restablecerClave(admin: AuthAdmin | null, rpc: Rpc, e: { userId: string; clave: string }): Promise<string> {
  if (!admin) throw new Invalida(SIN_CLAVE);
  const lista = (await rpc("listar_usuarios", {})) as Usuario[];
  const u = lista.find((x) => x.user_id === e.userId && x.activo);
  if (!u) throw new Invalida("Ese usuario no está activo en esta organización.");
  await rpc("registrar_clave_usuario", { p_user_id: e.userId, p_exito: true });
  if (!(await admin.cambiarClave(e.userId, e.clave))) {
    await rpc("registrar_clave_usuario", { p_user_id: e.userId, p_exito: false }).catch(() => {});
    throw new Invalida("No se pudo cambiar la contraseña. No se cambió nada; intenta de nuevo.");
  }
  return `Contraseña de ${u.correo} restablecida. Entrégasela en persona.`;
}
