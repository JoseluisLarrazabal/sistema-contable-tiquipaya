import "server-only";
import { createClient } from "@supabase/supabase-js";
import type { AuthAdmin } from "@/lib/usuarios-nucleo";
import { clasificar, opcionesSupabase } from "@/lib/supabase/comun";

// ÚNICO lugar que lee SUPABASE_SERVICE_ROLE_KEY (lo comprueba admin.test.ts). Esa clave salta toda la RLS: solo la usa la acción de
// usuarios, después de exigirRol("ADM"). Nunca se imprime, ni en errores: de cada fallo de Auth solo se deja el código.
export function hayClaveServicio(): boolean {
  return Boolean(process.env.SUPABASE_SERVICE_ROLE_KEY && process.env.NEXT_PUBLIC_SUPABASE_URL);
}

export function authAdmin(): AuthAdmin | null {
  const clave = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!clave || !url) return null;
  const { auth } = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false }, global: opcionesSupabase().global });
  const falla = (op: string, e: { code?: string; status?: number }) => console.error(`[usuarios] auth.${op} falló: ${e.status ?? ""} ${e.code ?? ""}`);
  return {
    async crear(correo, clave) {
      const { data, error } = await auth.admin.createUser({ email: correo, password: clave, email_confirm: true });
      if (error || !data.user) {
        if (error?.code === "email_exists" || error?.code === "user_already_exists") return { error: "existe" };
        falla("createUser", error ?? {});
        return { error: error ? clasificar(error) : "incierto" } as { error: "rechazo" | "incierto" };
      }
      return { id: data.user.id };
    },
    async borrar(id) {
      const { error } = await auth.admin.deleteUser(id);
      if (error) falla("deleteUser", error);
      return clasificar(error);
    },
    async cambiarClave(id, clave) {
      const { error } = await auth.admin.updateUserById(id, { password: clave });
      if (error) falla("updateUserById", error);
      return clasificar(error);
    },
  };
}
