// Consulta de la bitácora (AUD-01): tipos de lo que devuelve public.bitacora, filtros de la URL y enlaces. La base ya traduce a palabras y filtra por rol.
import { fechaReal } from "./fechas.ts";
import { ROLES, type Rol } from "./menu.ts";

export type Cambio = { campo: string; antes: string | null; despues: string | null };
export type Entrada = { id: number; fecha: string; hora: string; usuario: string | null; rol: string | null; modulo: string; objeto: string; accion: string;
  registro: string | null; cambios: Cambio[]; motivo: string | null; autorizado_por: string | null };
export type Pagina = { filas: Entrada[]; hay_mas: boolean; siguiente: number | null };
export type Opciones = { modulos: string[]; usuarios: { id: string; nombre: string }[] };

export type Filtros = { modulo?: string; usuario?: string; desde?: string; hasta?: string; antes?: number };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Param = string | string[] | undefined;
const uno = (v: Param) => (Array.isArray(v) ? v[0] : v)?.trim() || undefined;

export function leerFiltros(sp: Record<string, Param>): { filtros: Filtros; errores: string[] } {
  const errores: string[] = [];
  const filtros: Filtros = { modulo: uno(sp.m)?.slice(0, 80) };
  const u = uno(sp.u);
  if (u !== undefined) {
    if (UUID.test(u)) filtros.usuario = u.toLowerCase();
    else errores.push("El usuario pedido no es válido. Elígelo de la lista.");
  }
  for (const k of ["desde", "hasta"] as const) {
    const f = uno(sp[k]);
    if (f === undefined) continue;
    if (fechaReal(f)) filtros[k] = f;
    else errores.push(`La fecha «${f}» no es válida.`);
  }
  const antes = uno(sp.antes);
  if (antes !== undefined && /^[1-9]\d{0,15}$/.test(antes)) filtros.antes = Number(antes);
  return { filtros, errores };
}

export function rutaBitacora(f: Filtros): string {
  const q = new URLSearchParams();
  for (const [k, v] of [["m", f.modulo], ["u", f.usuario], ["desde", f.desde], ["hasta", f.hasta], ["antes", f.antes]] as const) if (v !== undefined) q.set(k, String(v));
  const s = q.toString();
  return `/configuracion/bitacora${s ? `?${s}` : ""}`;
}

export const nombreRol = (r: string | null) => (r && Object.hasOwn(ROLES, r) ? ROLES[r as Rol] : r);

// Lo que se lee de un campo: en una modificación, el antes y el después; al crear o eliminar, el valor que tenía.
export function textoCambio(accion: string, c: Cambio): string {
  const v = (x: string | null) => x ?? "vacío";
  if (accion === "Modificó") return `antes ${v(c.antes)}, ahora ${v(c.despues)}`;
  return v(c.despues ?? c.antes);
}
