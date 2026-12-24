// Lo que se guarda de un error: el mensaje y su código, nunca la pila ni el detalle de Postgres, que puede traer el dato rechazado.
export function textoDeError(args: unknown[]): string {
  return args.map((a) => {
    if (typeof a === "string") return a;
    if (typeof a !== "object" || a === null) return String(a);
    const { code, message, digest } = a as { code?: unknown; message?: unknown; digest?: unknown };
    return [code, message, digest && `(${digest})`].filter(Boolean).join(" ") || "error sin mensaje";
  }).join(" ").trim();
}

// Los parámetros pueden llevar el nombre que alguien buscó.
export const rutaSinDatos = (ruta: string) => ruta.split(/[?#]/)[0];
