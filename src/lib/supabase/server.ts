import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";

// Solo la clave publicable: los permisos los decide la base (RLS y exigir_rol) con el JWT del usuario.
export async function crearCliente() {
  const jar = await cookies();
  return createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, {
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
