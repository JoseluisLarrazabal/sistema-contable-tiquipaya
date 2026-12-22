import type { NombreIcono } from "@/components/icono";

export type Rol = "AUX" | "CON" | "ADM";

export const ROLES: Record<Rol, string> = { AUX: "Auxiliar de ventanilla", CON: "Contabilidad", ADM: "Administración" };

type Entrada = { etiqueta: string; icono: NombreIcono; roles: Rol[]; grupo: number; ruta?: string };
const TODOS: Rol[] = ["AUX", "CON", "ADM"];
const CONTABLES: Rol[] = ["CON", "ADM"];

// Única fuente del menú. Ocultar una entrada no es seguridad: cada página llama a exigirRol().
const MENU: Entrada[] = [
  { etiqueta: "Cobrar", icono: "banknote", roles: TODOS, grupo: 0, ruta: "/cobrar" },
  { etiqueta: "Otros ingresos", icono: "trending-up", roles: TODOS, grupo: 0, ruta: "/ingresos" },
  { etiqueta: "Vender material", icono: "package", roles: TODOS, grupo: 0 },
  { etiqueta: "Recibos", icono: "receipt-text", roles: TODOS, grupo: 0 },
  { etiqueta: "Egresos", icono: "trending-down", roles: CONTABLES, grupo: 1, ruta: "/egresos" },
  { etiqueta: "Cajas y arqueo", icono: "wallet", roles: CONTABLES, grupo: 1, ruta: "/caja" },
  { etiqueta: "Ahorros", icono: "piggy-bank", roles: CONTABLES, grupo: 1, ruta: "/ahorros" },
  { etiqueta: "Cuentas", icono: "hand-coins", roles: CONTABLES, grupo: 1, ruta: "/cuentas" },
  { etiqueta: "Socios y vehículos", icono: "users", roles: CONTABLES, grupo: 1, ruta: "/socios" },
  { etiqueta: "Kardex", icono: "clipboard-list", roles: CONTABLES, grupo: 1, ruta: "/kardex" },
  { etiqueta: "Reportes", icono: "file-text", roles: CONTABLES, grupo: 1, ruta: "/reportes" },
  { etiqueta: "Contabilidad", icono: "book-open", roles: CONTABLES, grupo: 1, ruta: "/contabilidad" },
  { etiqueta: "Configuración", icono: "settings", roles: CONTABLES, grupo: 1, ruta: "/configuracion" },
  { etiqueta: "Autorizaciones", icono: "check", roles: ["ADM"], grupo: 2 },
];

export type ItemMenu = Omit<Entrada, "roles">;

export function menuPara(rol: Rol): ItemMenu[] {
  return MENU.filter((e) => e.roles.includes(rol)).map((e) => ({ etiqueta: e.etiqueta, icono: e.icono, grupo: e.grupo, ruta: e.ruta }));
}
