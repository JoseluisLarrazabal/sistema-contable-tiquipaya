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

// "2026-12-01" -> «Diciembre de 2026», sin depender del idioma del navegador.
export const nombreMes = (iso: string) => {
  const t = new Date(`${iso}T12:00:00Z`).toLocaleDateString("es-BO", { month: "long", year: "numeric", timeZone: "UTC" });
  return t.charAt(0).toUpperCase() + t.slice(1);
};

// Los meses (AAAA-MM) desde `hasta` hacia atrás hasta `desde`, del más nuevo al más viejo.
export function mesesHacia(desde: string, hasta: string): string[] {
  const n = (m: string) => Number(m.slice(0, 4)) * 12 + Number(m.slice(5, 7)) - 1;
  return Array.from({ length: Math.max(1, n(hasta) - n(desde) + 1) }, (_, i) => `${Math.floor((n(hasta) - i) / 12)}-${String(((n(hasta) - i) % 12) + 1).padStart(2, "0")}`);
}
