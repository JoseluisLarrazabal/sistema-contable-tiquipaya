import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { conPlazo, esSesionInvalida, opcionesSupabase } from "@/lib/supabase/comun";

const PUBLICAS = ["/entrar", "/sin-acceso", "/pendientes"];

// Refresca la sesión y manda a /entrar a quien no la tenga. La autorización real vive en exigirRol() y en la base.
export async function proxy(request: NextRequest) {
  let response = NextResponse.next({ request });
  const supabase = createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, {
    ...opcionesSupabase(),
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll(lista, cabeceras) {
        lista.forEach(({ name, value }) => request.cookies.set(name, value));
        response = NextResponse.next({ request });
        lista.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
        // no-store: evita que un CDN guarde una respuesta con cookies de sesión
        Object.entries(cabeceras).forEach(([k, v]) => response.headers.set(k, v));
      },
    },
  });
  let anonimo = false;
  try {
    const { data, error } = await conPlazo(supabase.auth.getClaims());
    anonimo = !data?.claims && (!error || esSesionInvalida(error));
  } catch {
    // Si el servicio de autenticación no responde, la página decide qué mostrar.
  }
  // Las Server Actions responden por sí solas (motivo "sesion"): una redirección rompería su respuesta.
  if (anonimo && !PUBLICAS.includes(request.nextUrl.pathname) && !request.headers.has("next-action")) {
    const salida = NextResponse.redirect(new URL("/entrar", request.url));
    response.cookies.getAll().forEach((c) => salida.cookies.set(c));
    response.headers.forEach((v, k) => k === "cache-control" && salida.headers.set(k, v));
    return salida;
  }
  return response;
}

// Los dos emblemas se ven sin sesión (pantalla de entrada): se nombran uno por uno para no abrir ninguna ruta de datos.
export const config = { matcher: ["/((?!_next/static|_next/image|favicon.ico|emblema-tiquipaya\\.webp$|emblema-rueda\\.webp$).*)"] };
