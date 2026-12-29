import { Invalida, uuid } from "./socios-entrada.ts";

// Entrada de los formularios de /configuracion/usuarios, validada en el servidor. Quién puede qué lo decide la base (ROL-01).
export { Invalida, uuid };

export const ROLES_USUARIO: Record<string, string> = { ADM: "Administración", CON: "Contabilidad", AUX: "Auxiliar de ventanilla", SEC: "Secretaría de ahorro", VEN: "Delegado", FIS: "Fiscalización" };
export const PUEDE_ROL: Record<string, string> = {
  ADM: "Todo, incluidos usuarios, roles y contraseñas.",
  CON: "Todo menos usuarios, roles y contraseñas. Es el único que cambia precios.",
  AUX: "Cobra en ventanilla (el ahorro va con la hoja) y registra ingresos. No anula.",
  SEC: "Solo ahorro: lo devuelve, lleva el ahorro habitual e imprime esos recibos. No anula ni ve lo demás.",
  VEN: "Ve todo y no cambia nada. La venta de hojas y el ahorro se le habilitan en Configuración, Cajas. No anula.",
  FIS: "Ve todo y no cambia nada. Sin usuarios ni roles.",
};
export const CLAVE_MIN = 10;
const CLAVE_MAX = 72; // bcrypt (Auth) ignora lo que pase de 72 bytes: mejor rechazarlo que aceptar una clave más corta de lo que parece

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

export function correo(f: FormData, k: string): string {
  const v = crudo(f, k).toLowerCase();
  if (!v) throw new Invalida("Correo: es obligatorio.");
  if (v.length > 254 || !/^[^\s@,;<>()"']+@[^\s@,;<>()"']+\.[^\s@,;<>()"']+$/.test(v)) throw new Invalida("Correo: debe tener la forma nombre@dominio.com.");
  return v;
}

export function rolUsuario(f: FormData, k: string): string {
  const v = crudo(f, k);
  if (!Object.hasOwn(ROLES_USUARIO, v)) throw new Invalida("Elige el rol.");
  return v;
}

// La contraseña no se recorta: un espacio al final es parte de ella. Se valida solo el largo.
export function claveTemporal(f: FormData, k: string, nombre = "La contraseña temporal"): string {
  const v = f.get(k);
  if (typeof v !== "string" || v.length < CLAVE_MIN) throw new Invalida(`${nombre} debe tener al menos ${CLAVE_MIN} caracteres.`);
  if (new TextEncoder().encode(v).length > CLAVE_MAX) throw new Invalida(`${nombre} admite hasta ${CLAVE_MAX} caracteres.`);
  if (/[\u0000-\u001f\u007f]/.test(v)) throw new Invalida("La contraseña tiene caracteres no válidos.");
  return v;
}

// Sin 0/O, 1/l/I: se entrega por teléfono o papel. 54 símbolos y 16 caracteres ≈ 92 bits.
const ALFABETO = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789-_";
export function generarClave(largo = 16): string {
  const tope = 256 - (256 % ALFABETO.length); // descarta los bytes que sesgarían el reparto
  let s = "";
  while (s.length < largo) {
    for (const b of crypto.getRandomValues(new Uint8Array(largo * 2))) {
      if (b < tope && s.length < largo) s += ALFABETO[b % ALFABETO.length];
    }
  }
  return s;
}

// Cambio de la propia contraseña: la actual tal cual (sin recortar), la nueva con las reglas de siempre y repetida igual.
export function claveNueva(f: FormData, kActual: string, kNueva: string, kRepetida: string) {
  const actual = String(f.get(kActual) ?? "");
  if (!actual) throw new Invalida("Escribe tu contraseña actual.");
  const nueva = claveTemporal(f, kNueva, "La contraseña nueva");
  if (String(f.get(kRepetida) ?? "") !== nueva) throw new Invalida("La contraseña nueva y su repetición no coinciden.");
  if (nueva === actual) throw new Invalida("La contraseña nueva debe ser distinta de la actual.");
  return { actual, nueva };
}
