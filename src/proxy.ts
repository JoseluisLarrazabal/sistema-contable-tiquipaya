import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";

// Solo refresca la sesión. La autorización real vive en exigirRol() y en la base.
export async function proxy(request: NextRequest) {
  let response = NextResponse.next({ request });
  const supabase = createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, {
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
  try {
    await supabase.auth.getClaims();
  } catch {
    // Si el servicio de autenticación no responde, la página decide qué mostrar.
  }
  return response;
}

export const config = { matcher: ["/((?!_next/static|_next/image|favicon.ico).*)"] };
