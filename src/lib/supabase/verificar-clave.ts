import "server-only";
import { createClient } from "@supabase/supabase-js";
import { crearCliente } from "@/lib/supabase/server";
import { clasificar, opcionesSupabase } from "@/lib/supabase/comun";
import type { Resp } from "@/lib/usuarios-nucleo";
import { Invalida } from "@/lib/usuarios-entrada";

// Quién está conectado y cómo comprobar su contraseña: con un cliente aparte que no guarda sesión, así iniciar sesión con ella prueba que es la
// correcta sin tocar las cookies de esta persona. La usan «Cambiar clave» y «Cambiar el plan».
export async function claveDeQuienEsta(): Promise<{ id: string; sesion: string; verificar(clave: string): Promise<Resp> }> {
  const { data } = await (await crearCliente()).auth.getClaims();
  const correo = data?.claims?.email, id = data?.claims?.sub, sesion = data?.claims?.session_id;
  if (!correo || !id || !sesion) throw new Invalida("Tu sesión terminó. Sal y vuelve a entrar.");
  return {
    id, sesion,
    async verificar(clave) {
      // Cada llamada a Auth con su propio cliente (y su plazo de 8 s): si una agota el plazo, la siguiente no sale ya abortada.
      const v = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, {
        auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
        global: opcionesSupabase().global,
      });
      const { data: s, error } = await v.auth.signInWithPassword({ email: correo, password: clave });
      if (error) return error.status === 429 ? "incierto" : clasificar(error);
      await v.auth.signOut({ scope: "local" }).catch(() => {}); // solo esta sesión de comprobación, no las de la persona
      return s.session ? "ok" : "incierto";
    },
  };
}
