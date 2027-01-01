import type { NombreIcono } from "@/components/icono";

export type Rol = "AUX" | "SEC" | "VEN" | "FIS" | "CON" | "ADM";

export const ROLES: Record<Rol, string> = { AUX: "Auxiliar de ventanilla", SEC: "Secretaría de ahorro", VEN: "Delegado", FIS: "Fiscalización", CON: "Contabilidad", ADM: "Administración" };

// Quién cambia datos. VEN y FIS entran a las mismas pantallas que CON y ADM, pero sin formularios ni botones de acción.
export const ESCRIBE: Rol[] = ["CON", "ADM"];
export const LECTURA: Rol[] = ["CON", "ADM", "VEN", "FIS"];
export const escribe = (rol: Rol) => ESCRIBE.includes(rol);
export const soloMira = (rol: Rol) => rol === "VEN" || rol === "FIS";
// La bitácora no la ve Fiscalización (CTO, 30-dic).
export const BITACORA: Rol[] = ["CON", "ADM", "VEN"];
// Qué puede cobrar el delegado: apagado de fábrica, lo habilita Administración en Configuración, Cajas (ROL-06). La base lo vuelve a exigir.
export type Cobra = { hojas: boolean; ahorro: boolean };
export const NO_COBRA: Cobra = { hojas: false, ahorro: false };
// El responsable de una caja la cuenta aunque no entre a Cajas.
export const ARQUEO: Rol[] = [...LECTURA, "AUX", "SEC"];

type Entrada = { etiqueta: string; icono: NombreIcono; roles: Rol[]; grupo: number; ruta: string };
const VENTANILLA: Rol[] = ["AUX", "CON", "ADM"];

// Única fuente del menú. Ocultar una entrada no es seguridad: cada página llama a exigirRol().
const MENU: Entrada[] = [
  { etiqueta: "Cobrar", icono: "banknote", roles: [...VENTANILLA, "VEN"], grupo: 0, ruta: "/cobrar" },
  { etiqueta: "Otros ingresos", icono: "trending-up", roles: [...VENTANILLA, "VEN", "FIS"], grupo: 0, ruta: "/ingresos" },
  { etiqueta: "Vender material", icono: "shopping-cart", roles: VENTANILLA, grupo: 0, ruta: "/vender" },
  { etiqueta: "Resumen", icono: "layout-dashboard", roles: ESCRIBE, grupo: 1, ruta: "/resumen" },
  { etiqueta: "Egresos", icono: "trending-down", roles: LECTURA, grupo: 1, ruta: "/egresos" },
  { etiqueta: "Cajas y arqueo", icono: "wallet", roles: [...LECTURA, "AUX"], grupo: 1, ruta: "/caja" }, // la auxiliar, solo las suyas
  { etiqueta: "Recibos", icono: "receipt-text", roles: LECTURA, grupo: 1, ruta: "/recibos" },
  { etiqueta: "Ahorros", icono: "piggy-bank", roles: [...LECTURA, "SEC"], grupo: 1, ruta: "/ahorros" },
  { etiqueta: "Consulta de ahorros", icono: "receipt-text", roles: ["AUX", "SEC"], grupo: 1, ruta: "/ahorros/consulta" }, // Contabilidad llega desde «Ahorros»; la auxiliar solo tiene la consulta
  { etiqueta: "Arqueo de mi caja", icono: "wallet", roles: ["AUX", "SEC"], grupo: 1, ruta: "/caja/arqueo" },
  { etiqueta: "CxC y CxP", icono: "hand-coins", roles: LECTURA, grupo: 1, ruta: "/cuentas" },
  { etiqueta: "Materiales", icono: "package", roles: LECTURA, grupo: 1, ruta: "/materiales" },
  { etiqueta: "Socios y vehículos", icono: "users", roles: LECTURA, grupo: 1, ruta: "/socios" },
  { etiqueta: "Kardex", icono: "clipboard-list", roles: LECTURA, grupo: 1, ruta: "/kardex" },
  { etiqueta: "Reportes", icono: "file-text", roles: LECTURA, grupo: 1, ruta: "/reportes" },
  { etiqueta: "Contabilidad", icono: "book-open", roles: LECTURA, grupo: 1, ruta: "/contabilidad" },
  { etiqueta: "Fondos", icono: "layers", roles: LECTURA, grupo: 1, ruta: "/fondos" },
  { etiqueta: "Plan de cuentas", icono: "list-tree", roles: LECTURA, grupo: 1, ruta: "/plan" },
  { etiqueta: "Bitácora", icono: "history", roles: BITACORA, grupo: 1, ruta: "/bitacora" },
  { etiqueta: "Configuración", icono: "settings", roles: LECTURA, grupo: 1, ruta: "/configuracion" },
];

export type ItemMenu = Omit<Entrada, "roles">;

export function menuPara(rol: Rol, cobra: Cobra = NO_COBRA): ItemMenu[] {
  return MENU.filter((e) => e.roles.includes(rol) && (rol !== "VEN" || e.ruta !== "/cobrar" || cobra.hojas)).map((e) => ({ etiqueta: e.etiqueta, icono: e.icono, grupo: e.grupo, ruta: e.ruta }));
}

// La opción que se marca: la de ruta más larga que contiene a la actual.
export function rutaActiva(items: ItemMenu[], ruta: string): string | undefined {
  return items.map((i) => i.ruta).filter((r) => ruta === r || ruta.startsWith(`${r}/`)).sort((a, b) => b.length - a.length)[0];
}

// A dónde va quien pide una pantalla que no es suya: la primera de su menú.
export function inicio(rol: Rol, cobra?: Cobra): string {
  return menuPara(rol, cobra)[0].ruta;
}
