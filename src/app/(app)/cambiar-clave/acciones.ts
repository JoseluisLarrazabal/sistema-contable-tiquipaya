"use server";

import { createClient } from "@supabase/supabase-js";
import { crearAccion } from "@/lib/accion";
import { crearCliente } from "@/lib/supabase/server";
import { clasificar, opcionesSupabase } from "@/lib/supabase/comun";
import { cambiarClavePropia, type Propia, type Resp } from "@/lib/usuarios-nucleo";
import { claveNueva, Invalida } from "@/lib/usuarios-entrada";

const accion = crearAccion("clave", "/cambiar-clave", "AUX", "SEC", "VEN", "FIS", "CON", "ADM");

// Cambia la contraseña de quien está conectado, con su propia sesión (nunca la clave de servicio). La actual se comprueba aquí en el servidor
// con un cliente aparte que no guarda sesión: iniciar sesión con ella prueba que es la correcta sin tocar las cookies de esta persona.
export const cambiarMiClave = accion(async (f, rpc) => {
  const e = claveNueva(f, "actual", "nueva", "repetida");
  // Cada llamada a Auth con su propio cliente (y su plazo de 8 s): si una agota el plazo, la siguiente no sale ya abortada.
  const { data } = await (await crearCliente()).auth.getClaims();
  const correo = data?.claims?.email;
  if (!correo) throw new Invalida("Tu sesión terminó. Sal y vuelve a entrar.");
  const p: Propia = {
    async verificar(actual): Promise<Resp> {
      const v = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, {
        auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
        global: opcionesSupabase().global,
      });
      const { data: s, error } = await v.auth.signInWithPassword({ email: correo, password: actual });
      if (error) return error.status === 429 ? "incierto" : clasificar(error);
      await v.auth.signOut({ scope: "local" }).catch(() => {}); // solo esta sesión de comprobación, no las de la persona
      return s.session ? "ok" : "incierto";
    },
    async actualizar(nueva, actual) {
      const { error } = await (await crearCliente()).auth.updateUser({ password: nueva, current_password: actual });
      return clasificar(error);
    },
    async cerrarOtras() {
      await (await crearCliente()).auth.signOut({ scope: "others" });
    },
  };
  return { ok: await cambiarClavePropia(p, rpc, e) };
});
