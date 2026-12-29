// Dinero en centavos enteros: nunca se suma ni se compara con decimales binarios.

// "12", "12,5", "12.50", "1.234,56" -> centavos. El punto de miles solo vale bien agrupado y con coma decimal
// ("1.234" es ambiguo). Sin signo. Vacío o basura -> null.
export function parsearMonto(texto: string): number | null {
  const t = texto.trim();
  const conMiles = /^[1-9]\d{0,2}(\.\d{3})+,\d{1,2}$/.test(t);
  const m = /^(\d{1,12})(?:[.,](\d{1,2}))?$/.exec(conMiles ? t.replaceAll(".", "") : t);
  if (!m) return null;
  return Number(m[1]) * 100 + Number((m[2] ?? "").padEnd(2, "0"));
}

// 123450 -> "1.234,50"
export function formatearMonto(centavos: number): string {
  const neg = centavos < 0;
  const c = Math.abs(centavos);
  const ent = String(Math.floor(c / 100)).replace(/\B(?=(\d{3})+$)/g, ".");
  return `${neg ? "-" : ""}${ent},${String(c % 100).padStart(2, "0")}`;
}

export const formatearBs = (centavos: number) => `Bs ${formatearMonto(centavos)}`;

// El servidor recibe y devuelve numeric: 9000 -> 90, y "90.00" -> 9000.
export const aBs = (centavos: number) => centavos / 100;
export const aCentavos = (bs: number) => Math.round(bs * 100);

// Centavos de dólar a centavos de boliviano con una tasa de hasta 6 decimales; en enteros, para redondear igual que la base.
export const equivalenteBs = (centavosUsd: number, tasa: number) => Math.round((centavosUsd * Math.round(tasa * 1e6)) / 1e6);

export const totalCobro = (nSemanas: number, precio: number, ahorro: number) => nSemanas * precio + ahorro;
export const vuelto = (efectivo: number, total: number) => efectivo - total;
