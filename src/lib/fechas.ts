// Fecha de hoy en la zona de la organización (Bolivia), como AAAA-MM-DD: la base usa app.hoy() y la UI no ofrece fechas posteriores.
// shortcut: zona fija de la única org; leerla de org.zona_horaria si hay multi-sindicato
export const hoyIso = (ahora = new Date()) => ahora.toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });

// AAAA-MM-DD que existe en el calendario (rechaza 2026-02-30 y años absurdos).
export function fechaReal(s: string): boolean {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
  if (!m) return false;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  if (y < 1900) return false;
  const f = new Date(Date.UTC(y, mo - 1, d));
  return f.getUTCFullYear() === y && f.getUTCMonth() === mo - 1 && f.getUTCDate() === d;
}
