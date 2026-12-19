// Validación de la entrada de cobrarHojas en la frontera del Server Action: lo que llega del navegador no es de fiar.

export function esFechaReal(s: unknown): s is string {
  const m = typeof s === "string" ? /^(\d{4})-(\d{2})-(\d{2})$/.exec(s) : null;
  if (!m) return false;
  const [y, mes, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const f = new Date(Date.UTC(y, mes - 1, d));
  return f.getUTCFullYear() === y && f.getUTCMonth() === mes - 1 && f.getUTCDate() === d;
}

export function entradaCobroValida(lunes: unknown, ahorro: unknown, totalEsperado: unknown): boolean {
  return (
    Array.isArray(lunes) && lunes.length >= 1 && lunes.length <= 53 && lunes.every(esFechaReal) &&
    (ahorro === null || (typeof ahorro === "number" && Number.isFinite(ahorro))) &&
    typeof totalEsperado === "number" && Number.isFinite(totalEsperado)
  );
}
