// Opciones compartidas por los dos clientes de servidor (proxy y Server Components).

const ESPERA_MS = 8000;

// Sin tope, una caída del servicio de autenticación deja la petición colgada ~25 s (auth-js reintenta el refresco varias veces).
// El plazo es uno por cliente (o sea, por petición): vencido, los reintentos abortan al instante en vez de esperar 8 s cada uno.
function fetchConTope(): typeof fetch {
  let tope: AbortSignal | undefined;
  return (entrada, init) => {
    tope ??= AbortSignal.timeout(ESPERA_MS);
    return fetch(entrada, { ...init, signal: init?.signal ? AbortSignal.any([init.signal, tope]) : tope });
  };
}

// auth-js duerme entre reintentos (hasta ~25 s) aunque el fetch ya aborte: el plazo duro de la petición se impone con esta carrera.
export function conPlazo<T>(trabajo: Promise<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    const reloj = setTimeout(() => reject(new Error("auth: el servicio no respondió a tiempo")), ESPERA_MS);
    trabajo.then(resolve, reject).finally(() => clearTimeout(reloj));
  });
}

// Función: cada cliente necesita su propio plazo.
export const opcionesSupabase = () => ({
  // No hay cliente de navegador: la cookie de sesión solo la lee el servidor.
  cookieOptions: { httpOnly: true, secure: process.env.NODE_ENV === "production", sameSite: "lax" as const },
  global: { fetch: fetchConTope() },
});

// Sesión ausente o rechazada por el servicio (4xx, token inválido): es "anónimo". Lo demás (red, 5xx) es una caída y no debe disfrazarse de cierre de sesión.
export function esSesionInvalida(error: { name?: string; status?: number }) {
  if (error.name === "AuthSessionMissingError" || error.name === "AuthInvalidJwtError" || error.name === "AuthInvalidTokenResponseError") return true;
  return typeof error.status === "number" && error.status >= 400 && error.status < 500;
}

// Resultado de una llamada de escritura a Auth: sin error = ok; 4xx = Auth contestó que no (no se hizo); sin respuesta o 5xx = no se sabe (puede haberse hecho).
export function clasificar(error: { status?: number } | null | undefined): "ok" | "rechazo" | "incierto" {
  if (!error) return "ok";
  return typeof error.status === "number" && error.status >= 400 && error.status < 500 ? "rechazo" : "incierto";
}
