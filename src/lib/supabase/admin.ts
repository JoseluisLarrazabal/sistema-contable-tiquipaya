import "server-only";
import { createClient } from "@supabase/supabase-js";
import type { AuthAdmin } from "@/lib/usuarios-nucleo";
import { clasificar, opcionesSupabase } from "@/lib/supabase/comun";

// ÚNICO lugar que lee SUPABASE_SERVICE_ROLE_KEY (lo comprueba admin.test.ts). Esa clave salta toda la RLS: solo la usan la acción de
// usuarios, después de exigirRol("ADM"); «Cambiar el plan», que solo llama a otorgar_permiso_plan tras comprobar la contraseña; la tasa del día
// (src/lib/tasa.ts), que solo llama a registrar_tasa_bcb; y el registro de errores, que solo llama a registrar_error. Nunca se imprime, ni en errores: de cada fallo de Auth solo se deja el código.
export function hayClaveServicio(): boolean {
  return Boolean(process.env.SUPABASE_SERVICE_ROLE_KEY && process.env.NEXT_PUBLIC_SUPABASE_URL);
}

// Anota un fallo técnico. Nunca lanza ni usa console.error: ese registro termina aquí mismo y daría vueltas.
export async function guardarError(ruta: string, mensaje: string): Promise<void> {
  const clave = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!clave || !url) return;
  try {
    const { error } = await createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false }, global: opcionesSupabase().global })
      .rpc("registrar_error", { p_ruta: ruta, p_mensaje: mensaje });
    if (error) console.warn(`registrar_error: ${error.code ?? ""} ${error.message}`);
  } catch (e) {
    console.warn("registrar_error:", e);
  }
}

// Abre los cambios del plan, en esa sesión y hasta salir, a quien ACABA de escribir bien su contraseña: llamar solo después de comprobarla.
export async function otorgarPermisoPlan(userId: string, sesion: string): Promise<boolean> {
  const clave = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!clave || !url) return false;
  const { error } = await createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false }, global: opcionesSupabase().global })
    .rpc("otorgar_permiso_plan", { p_user_id: userId, p_sesion: sesion });
  if (error) console.error(`[plan] otorgar_permiso_plan falló: ${error.code ?? ""} ${error.message}`);
  return !error;
}

// La tasa oficial que el SERVIDOR leyó del BCB, para la organización de la sesión. La base no pisa una ya registrada.
export async function registrarTasaBcb(org: string, fecha: string, valor: number, evidencia: string): Promise<void> {
  const clave = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!clave || !url) return;
  const { error } = await createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false }, global: opcionesSupabase().global })
    .rpc("registrar_tasa_bcb", { p_org: org, p_fecha: fecha, p_valor: valor, p_evidencia: evidencia });
  if (error) console.error(`[tasa] registrar_tasa_bcb falló: ${error.code ?? ""} ${error.message}`);
}

export function authAdmin(): AuthAdmin | null {
  const clave = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!clave || !url) return null;
  // Un cliente por operación: cada uno trae su propio plazo de 8 s. Con uno compartido, si crear agota el plazo, el borrado compensatorio sale abortado.
  const cliente = () => createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false }, global: opcionesSupabase().global }).auth;
  const falla = (op: string, e: { code?: string; status?: number }) => console.error(`[usuarios] auth.${op} falló: ${e.status ?? ""} ${e.code ?? ""}`);
  return {
    async crear(correo, clave) {
      const { data, error } = await cliente().admin.createUser({ email: correo, password: clave, email_confirm: true });
      if (error || !data.user) {
        if (error?.code === "email_exists" || error?.code === "user_already_exists") return { error: "existe" };
        falla("createUser", error ?? {});
        return { error: error ? clasificar(error) : "incierto" } as { error: "rechazo" | "incierto" };
      }
      return { id: data.user.id };
    },
    async borrar(id) {
      const { error } = await cliente().admin.deleteUser(id);
      if (error) falla("deleteUser", error);
      return clasificar(error);
    },
    async cambiarClave(id, clave) {
      const { error } = await cliente().admin.updateUserById(id, { password: clave });
      if (error) falla("updateUserById", error);
      return clasificar(error);
    },
  };
}
