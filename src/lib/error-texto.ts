// Lo que se guarda de un error: el mensaje y su código, nunca la pila ni el detalle de Postgres, que puede traer el dato rechazado.
export function textoDeError(args: unknown[]): string {
  return args.map((a) => {
    if (typeof a === "string") return a;
    if (typeof a !== "object" || a === null) return String(a);
    const { code, message, digest } = a as { code?: unknown; message?: unknown; digest?: unknown };
    return [code, message, digest && `(${digest})`].filter(Boolean).join(" ") || "error sin mensaje";
  }).join(" ").trim();
}

// Los parámetros pueden llevar el nombre que alguien buscó, y el identificador dice de quién era la ficha.
export const rutaSinDatos = (ruta: string) => ruta.split(/[?#]/)[0].replace(/[0-9a-f]{8}-[0-9a-f-]{27}/gi, "[id]");

// Los avisos del código empiezan con un nombre: «caja: …», «reporte caja-ahorro: …», «[socios] …». Los de Next llevan color o símbolo.
export const esAvisoPropio = (a: unknown) => typeof a === "string" && /^(\[[\w -]+\]|[\w/. -]+:)/.test(a);
