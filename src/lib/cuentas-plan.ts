// CTB-10: lo que la pantalla del plan deduce de la cuenta madre. La base vuelve a validar todo al guardar.
export type CuentaPlan = {
  id: string; codigo: string; nombre: string; nivel: number; naturaleza: string; clase: string; imputable: boolean;
  requiere_auxiliar: boolean; moneda: string; rubro_eeff: string | null; activa: boolean;
};

export const CLASES: Record<string, string> = { activo: "Activo", pasivo: "Pasivo", patrimonio: "Patrimonio", ingreso: "Ingreso", gasto: "Gasto" };

// Cifras de cada nivel del código: clase, grupo, subgrupo, cuenta y subcuenta.
const LARGOS = [1, 2, 3, 5, 7];
export const largoHijo = (madre: string): number | undefined => LARGOS[LARGOS.indexOf(madre.length) + 1];
export const codigoMadre = (codigo: string) => codigo.slice(0, LARGOS[LARGOS.indexOf(codigo.length) - 1] ?? 0);

// Admite cuentas debajo: agrupa (no recibe movimientos), está encendida y no es del último nivel.
export const esMadre = (c: CuentaPlan) => !c.imputable && c.activa && !!largoHijo(c.codigo);

const hijasDe = (madre: string, cuentas: CuentaPlan[]) => cuentas.filter((c) => c.codigo.length === largoHijo(madre) && c.codigo.startsWith(madre));

export const naturalezaDe = (clase: string) => (clase === "activo" || clase === "gasto" ? "deudora" : "acreedora");

// «Disponibilidades» marca cajas y bancos; la base no lo admite en un grupo.
export const rubroPara = (rubro: string, grupo: boolean) => (grupo && rubro.trim().toLowerCase() === "disponibilidades" ? "" : rubro);

// El que sigue al mayor de ese nivel; si ya no entra, el primer hueco. "" si está lleno.
export function codigoSugerido(madre: string, cuentas: CuentaPlan[]): string {
  const largo = largoHijo(madre);
  if (!largo) return "";
  const cifras = largo - madre.length, tope = 10 ** cifras - 1;
  const usados = new Set(hijasDe(madre, cuentas).map((c) => Number(c.codigo.slice(madre.length))));
  let n = Math.max(0, ...usados) + 1;
  if (n > tope) for (n = 1; usados.has(n); n++);
  return n > tope ? "" : madre + String(n).padStart(cifras, "0");
}

// Clase y naturaleza salen de la madre. Moneda, rubro y subcuenta, de las hermanas (la madre suele no tener rubro); sin hermanas, de la madre.
export function heredado(madre: CuentaPlan, cuentas: CuentaPlan[]) {
  const hijas = hijasDe(madre.codigo, cuentas).filter((c) => c.activa);
  const comun = <T>(v: T[], si: T) => (v.length && v.every((x) => x === v[0]) ? v[0] : si);
  // Grupo si todas las hermanas lo son; sin hermanas, si debajo todavía cabe otro nivel. El último nivel nunca es grupo.
  const cabe = (largoHijo(madre.codigo) ?? 7) < 7;
  return {
    grupo: cabe && (hijas.length ? hijas.every((c) => !c.imputable) : madre.codigo.length < 5),
    clase: madre.clase,
    naturaleza: madre.naturaleza,
    moneda: comun(hijas.map((c) => c.moneda), madre.moneda),
    rubro: comun(hijas.map((c) => c.rubro_eeff), madre.rubro_eeff) ?? "",
    auxiliar: comun(hijas.map((c) => c.requiere_auxiliar), false),
  };
}

const clave = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
export function buscarCuentas(cuentas: CuentaPlan[], texto: string): CuentaPlan[] {
  const q = clave(texto.trim());
  return q ? cuentas.filter((c) => c.codigo.startsWith(q) || clave(c.nombre).includes(q)) : cuentas;
}
