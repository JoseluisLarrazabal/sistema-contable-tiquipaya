import { VACIA, type EntradaEgreso } from "./egresos-entrada.ts";
import { UUID } from "./socios-entrada.ts";

// Un envío sin respuesta: se guarda ANTES de enviar y se borra cuando se sabe el resultado. Así, aunque la persona recargue la pestaña (F5)
// o la sesión venza, la pantalla puede preguntar al servidor por la clave y no registrar el egreso dos veces. Va atado al usuario.
export type Pendiente = { usuario: string; clave: string; entrada: EntradaEgreso; aceptado: boolean; persona: { nombre: string; codigo: string } | null };
export type Almacen = Pick<Storage, "getItem" | "setItem" | "removeItem">;
export const LLAVE_PENDIENTE = "egreso-pendiente";

// Sin sessionStorage (modo privado, política del navegador) la pantalla funciona como antes: recuperación solo mientras no se recarga.
export function almacenDeSesion(): Almacen | null {
  try {
    return window.sessionStorage;
  } catch {
    return null;
  }
}

export function guardarPendiente(a: Almacen | null, p: Pendiente): void {
  try {
    a?.setItem(LLAVE_PENDIENTE, JSON.stringify(p));
  } catch {
    // cuota o acceso denegado: se sigue sin recuperación tras recargar
  }
}

export function borrarPendiente(a: Almacen | null): void {
  try {
    a?.removeItem(LLAVE_PENDIENTE);
  } catch {
    // nada que borrar
  }
}

// Devuelve el envío pendiente del usuario, o null. Lo ajeno (otro usuario) o dañado se borra: no es recuperable y no debe quedar a la vista.
export function leerPendiente(a: Almacen | null, usuario: string): Pendiente | null {
  let crudo: string | null;
  try {
    crudo = a?.getItem(LLAVE_PENDIENTE) ?? null;
  } catch {
    return null;
  }
  if (crudo === null) return null;
  const p = validar(crudo);
  if (!p || p.usuario !== usuario) {
    borrarPendiente(a);
    return null;
  }
  return p;
}

function validar(crudo: string): Pendiente | null {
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
  const entrada = { ...VACIA };
  for (const k of Object.keys(VACIA) as (keyof EntradaEgreso)[]) {
    if (typeof e[k] !== "string") return null;
    entrada[k] = e[k];
  }
  let persona: Pendiente["persona"] = null;
  if (o.persona !== null && o.persona !== undefined) {
    const q = o.persona as Record<string, unknown>;
    if (typeof q !== "object" || typeof q.nombre !== "string" || typeof q.codigo !== "string") return null;
    persona = { nombre: q.nombre, codigo: q.codigo };
  }
  return { usuario: o.usuario, clave: o.clave, entrada, aceptado: o.aceptado, persona };
}
