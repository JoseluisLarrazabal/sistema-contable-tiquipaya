import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { io } from "next/cache";
import { opcionesSupabase } from "@/lib/supabase/comun";

// Solo la clave publicable: los permisos los decide la base (RLS y exigir_rol) con el JWT del usuario.
export async function crearCliente() {
  const jar = await cookies();
  // El cliente de Supabase lee Date.now() al arrancar: sin esto Cache Components lo trata como lectura del prerender y falla (React #441 en producción).
  await io();
  return createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, {
    ...opcionesSupabase(),
    cookies: {
      getAll: () => jar.getAll(),
      setAll(lista) {
        try {
          lista.forEach(({ name, value, options }) => jar.set(name, value, options));
        } catch {
          // En un Server Component no se pueden escribir cookies; el proxy ya refrescó la sesión.
        }
      },
    },
  });
}
