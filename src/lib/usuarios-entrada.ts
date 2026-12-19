import { Invalida, uuid } from "./socios-entrada.ts";

// Entrada de los formularios de /configuracion/usuarios, validada en el servidor. Quién puede qué lo decide la base (ROL-01).
export { Invalida, uuid };

export const ROLES_USUARIO: Record<string, string> = { ADM: "Administración", CON: "Contabilidad", AUX: "Auxiliar de ventanilla" };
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
export function claveTemporal(f: FormData, k: string): string {
  const v = f.get(k);
  if (typeof v !== "string" || v.length < CLAVE_MIN) throw new Invalida(`La contraseña temporal debe tener al menos ${CLAVE_MIN} caracteres.`);
  if (new TextEncoder().encode(v).length > CLAVE_MAX) throw new Invalida(`La contraseña temporal admite hasta ${CLAVE_MAX} caracteres.`);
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
