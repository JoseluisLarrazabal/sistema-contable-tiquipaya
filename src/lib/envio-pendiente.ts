import { UUID } from "./socios-entrada.ts";

// Un envío sin respuesta: se guarda ANTES de enviar y se borra cuando se sabe el resultado. Así, aunque la persona recargue la pestaña (F5)
// o la sesión venza, la pantalla puede preguntar al servidor por la clave y no registrar el documento dos veces. Va atado al usuario.
// Cada pantalla usa su propia llave de almacenamiento y su formulario vacío (que fija qué campos de texto se esperan).
export type Referencia = { nombre: string; codigo: string };
// editable: el servidor respondió que no se registró (sesión vencida): vuelve como formulario y se valida entero. Sin la marca, no se sabe: pendiente.
export type Pendiente<E extends Record<string, string>> = { usuario: string; clave: string; entrada: E; aceptado: boolean; persona: Referencia | null; editable?: true };
export type Almacen = Pick<Storage, "getItem" | "setItem" | "removeItem">;

// Sin sessionStorage (modo privado, política del navegador) la pantalla funciona como antes: recuperación solo mientras no se recarga.
export function almacenDeSesion(): Almacen | null {
  try {
    return window.sessionStorage;
  } catch {
    return null;
  }
}

export function guardarPendiente<E extends Record<string, string>>(a: Almacen | null, llave: string, p: Pendiente<E>): void {
  try {
    a?.setItem(llave, JSON.stringify(p));
  } catch {
    // cuota o acceso denegado: se sigue sin recuperación tras recargar
  }
}

export function borrarPendiente(a: Almacen | null, llave: string): void {
  try {
    a?.removeItem(llave);
  } catch {
    // nada que borrar
  }
}

// Devuelve el envío pendiente del usuario, o null. Lo ajeno (otro usuario) o dañado se borra: no es recuperable y no debe quedar a la vista.
// nuevos: campos que un envío guardado por una versión anterior no trae; se leen vacíos en vez de descartarlo.
export function leerPendiente<E extends Record<string, string>>(a: Almacen | null, llave: string, usuario: string, vacia: E, nuevos: (keyof E)[] = []): Pendiente<E> | null {
  let crudo: string | null;
  try {
    crudo = a?.getItem(llave) ?? null;
  } catch {
    return null;
  }
  if (crudo === null) return null;
  const p = validar(crudo, vacia, nuevos);
  if (!p || p.usuario !== usuario) {
    borrarPendiente(a, llave);
    return null;
  }
  return p;
}

function validar<E extends Record<string, string>>(crudo: string, vacia: E, nuevos: (keyof E)[]): Pendiente<E> | null {
  let x: unknown;
  try {
    x = JSON.parse(crudo);
  } catch {
    return null;
  }
  if (typeof x !== "object" || x === null) return null;
  const o = x as Record<string, unknown>;
  if (typeof o.usuario !== "string" || typeof o.clave !== "string" || !UUID.test(o.clave) || typeof o.aceptado !== "boolean") return null;
  if (typeof o.entrada !== "object" || o.entrada === null) return null;
  const e = o.entrada as Record<string, unknown>;
  const entrada = { ...vacia };
  for (const k of Object.keys(vacia) as (keyof E)[]) {
    if (e[k as string] === undefined && nuevos.includes(k)) continue;
    if (typeof e[k as string] !== "string") return null;
    entrada[k] = e[k as string] as E[keyof E];
  }
  let persona: Referencia | null = null;
  if (o.persona !== null && o.persona !== undefined) {
    const q = o.persona as Record<string, unknown>;
    if (typeof q !== "object" || typeof q.nombre !== "string" || typeof q.codigo !== "string") return null;
    persona = { nombre: q.nombre, codigo: q.codigo };
  }
  return { usuario: o.usuario, clave: o.clave, entrada, aceptado: o.aceptado, persona, ...(o.editable === true && { editable: true as const }) };
}
