// Feriados de Bolivia que afectan a Cochabamba, calculados para proponerlos: la contadora los revisa y los guarda (un decreto puede moverlos).
// Base: DS 2750 art. 2 (nacionales) y art. 3 según DS 5483 (2025): el que cae domingo pasa al lunes. El 14 de septiembre es la efeméride de Cochabamba.
export type Feriado = { fecha: string; nombre: string };

const iso = (d: Date) => d.toISOString().slice(0, 10);
const dia = (anio: number, mes: number, d: number) => new Date(Date.UTC(anio, mes - 1, d));
const mas = (d: Date, n: number) => new Date(d.getTime() + n * 86_400_000);

// Domingo de Pascua (cómputo gregoriano).
export function pascua(anio: number): string {
  const a = anio % 19, b = Math.floor(anio / 100), c = anio % 100;
  const h = (19 * a + b - Math.floor(b / 4) - Math.floor((b - Math.floor((b + 8) / 25) + 1) / 3) + 15) % 30;
  const l = (32 + 2 * (b % 4) + 2 * Math.floor(c / 4) - h - (c % 4)) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const n = h + l - 7 * m + 114;
  return iso(dia(anio, Math.floor(n / 31), (n % 31) + 1));
}

export function feriadosDe(anio: number): Feriado[] {
  const p = new Date(`${pascua(anio)}T00:00:00Z`);
  const lista: [Date, string][] = [
    [dia(anio, 1, 1), "Año Nuevo"],
    [dia(anio, 1, 22), "Día del Estado Plurinacional"],
    [mas(p, -48), "Lunes de Carnaval"],
    [mas(p, -47), "Martes de Carnaval"],
    [mas(p, -2), "Viernes Santo"],
    [dia(anio, 5, 1), "Día del Trabajo"],
    [mas(p, 60), "Corpus Christi"],
    [dia(anio, 6, 21), "Año Nuevo Andino Amazónico"],
    [dia(anio, 8, 6), "Día de la Independencia"],
    [dia(anio, 9, 14), "Aniversario de Cochabamba"],
    [dia(anio, 11, 2), "Día de los Difuntos"],
    [dia(anio, 12, 25), "Navidad"],
  ];
  return lista.map(([d, nombre]) => (d.getUTCDay() === 0 ? { fecha: iso(mas(d, 1)), nombre: `${nombre} (pasa al lunes)` } : { fecha: iso(d), nombre }))
    .sort((a, b) => a.fecha.localeCompare(b.fecha));
}
