import { formatearBs, parsearMonto } from "./dinero.ts";
import { Invalida } from "./socios-entrada.ts";

// Reglas de pantalla de /configuracion/conceptos. La base sigue decidiendo; esto solo evita ir y volver por errores previsibles.

export type Concepto = {
  id: string; codigo: string; nombre: string; naturaleza: string; serie: string; fondo: string | null; exige_persona: boolean; activo: boolean;
  importe_libre: boolean; roles_habilitados: string[]; precio_vigente: number | null; tiene_regla: boolean | null; uso: string | null; precio_estable: boolean;
};
export type Tarifa = { id: string; concepto: string; vigente_desde: string; precio: number; vigente: boolean };
export type Reparto = { fondo: string; importe: number };
export type LineaRegla = {
  regla_id: string; concepto: string; sentido: "entrada" | "salida"; moneda: string | null; vigente_desde: string; vigente: boolean; n: number;
  lado: "debe" | "haber"; cuenta_codigo: string | null; caja_ref: string | null; importe: string; con_persona: boolean; con_fondo: boolean; fondos: Reparto[] | null;
};
export type Regla = { id: string; sentido: "entrada" | "salida"; moneda: string | null; desde: string; vigente: boolean; lineas: LineaRegla[] };

// `simple`: su regla es de una sola cuenta (guardar_regla_simple). Material (costo) y traspaso (dos cajas) la crean INV-01 y BAN-01.
export const NATURALEZAS: Record<string, { etiqueta: string; simple: boolean }> = {
  ingreso_libre: { etiqueta: "Ingreso", simple: true },
  ingreso_restringido: { etiqueta: "Ingreso con fondo propio", simple: true },
  ahorro: { etiqueta: "Ahorro de afiliados", simple: true },
  egreso: { etiqueta: "Egreso (gasto)", simple: true },
  pasivo_tercero: { etiqueta: "Dinero de terceros", simple: true },
  garantia: { etiqueta: "Garantía", simple: true },
  aporte_patrimonial: { etiqueta: "Aporte patrimonial", simple: true },
  cobro_cxc: { etiqueta: "Cobro de una cuenta por cobrar", simple: true },
  material: { etiqueta: "Venta de material", simple: false },
  traspaso: { etiqueta: "Traspaso entre cajas", simple: false },
};
export const VENDIBLES = ["ingreso_libre", "ingreso_restringido", "material"]; // los únicos que la ventanilla (AUX) puede cobrar
export const SOLO_LIBRES = ["egreso", "traspaso"]; // salen dinero: el importe lo pone quien paga, no hay tarifa

// Única lista de usos de un concepto, para ampliarla (nivelación, frecuencias) sin tocar las pantallas. La base los valida de nuevo (concepto_uso_*).
export type Uso = { etiqueta: string; serie?: string; aplica: (c: Pick<Concepto, "naturaleza" | "importe_libre">) => boolean; requisito: string };
const ingresoConPrecio: Uso["aplica"] = (c) => (c.naturaleza === "ingreso_libre" || c.naturaleza === "ingreso_restringido") && !c.importe_libre;
export const USOS: Record<string, Uso> = {
  hoja: { etiqueta: "Hoja de ruta", serie: "HR", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  nivelacion: { etiqueta: "Nivelación de hojas", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  frecuencia_semanal: { etiqueta: "Frecuencia semanal", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  frecuencia_anual: { etiqueta: "Frecuencia anual", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  ahorro: { etiqueta: "Ahorro", serie: "AH", aplica: (c) => c.naturaleza === "ahorro" && c.importe_libre, requisito: "un ahorro con importe libre" },
};

export const sentidoDe = (naturaleza: string): "entrada" | "salida" => (naturaleza === "egreso" ? "salida" : "entrada");

export function agruparReglas(lineas: LineaRegla[]): Regla[] {
  const m = new Map<string, Regla>();
  for (const l of lineas) {
    const r = m.get(l.regla_id) ?? { id: l.regla_id, sentido: l.sentido, moneda: l.moneda, desde: l.vigente_desde, vigente: l.vigente, lineas: [] };
    r.lineas.push(l);
    m.set(l.regla_id, r);
  }
  for (const r of m.values()) r.lineas.sort((a, b) => a.n - b.n);
  return [...m.values()].sort((a, b) => b.desde.localeCompare(a.desde));
}

// La que usaría el asiento de un cobro en Bs hoy: la del sentido del concepto que rige, la de moneda propia primero.
export function reglaVigente(reglas: Regla[], naturaleza: string): Regla | undefined {
  const s = sentidoDe(naturaleza);
  const c = reglas.filter((r) => r.vigente && r.sentido === s && (r.moneda === null || r.moneda === "BOB"));
  return c.find((r) => r.moneda === "BOB") ?? c[0];
}

// Lo que rige en una fecha (no solo hoy): el precio, en centavos, y la regla de cobro en Bs, como las elige la base.
export function precioEn(tarifas: { vigente_desde: string; precio: number }[], fecha: string): number | null {
  const t = tarifas.filter((x) => x.vigente_desde <= fecha).sort((a, b) => b.vigente_desde.localeCompare(a.vigente_desde))[0];
  return t ? centavos(t.precio) : null;
}
export function reglaEn(reglas: Regla[], naturaleza: string, fecha: string): Regla | undefined {
  const s = sentidoDe(naturaleza);
  const c = reglas.filter((r) => r.sentido === s && (r.moneda === null || r.moneda === "BOB") && r.desde <= fecha).sort((a, b) => b.desde.localeCompare(a.desde));
  return c.find((r) => r.moneda === "BOB") ?? c[0];
}

export const cuentaDe = (r: Regla) => r.lineas.find((l) => l.cuenta_codigo)?.cuenta_codigo ?? null;
export const repartoDe = (r: Regla): Reparto[] | null => r.lineas.find((l) => l.fondos?.length)?.fondos ?? null;
export const centavos = (bs: number) => Math.round(bs * 100);
export const sumaCentavos = (f: Reparto[]) => f.reduce((t, x) => t + centavos(x.importe), 0);

// Lo que le falta a un concepto activo para poder cobrarse (en palabras de contabilidad).
export function faltas(c: Concepto, regla: Regla | undefined): string[] {
  const f: string[] = [];
  if (!regla) f.push("la cuenta contable");
  if (!c.importe_libre && c.precio_vigente === null) f.push("el precio");
  const rep = regla && repartoDe(regla);
  if (rep && c.precio_vigente !== null && sumaCentavos(rep) !== centavos(c.precio_vigente)) f.push("un reparto que sume el precio");
  return f;
}

export function diferencia(suma: number, objetivo: number | null): string {
  if (objetivo === null) return suma > 0 ? `Suma ${formatearBs(suma)}.` : "Todavía no hay importes.";
  if (suma === objetivo) return `Suma ${formatearBs(suma)}: cuadra con el precio.`;
  return suma < objetivo ? `Suma ${formatearBs(suma)}: faltan ${formatearBs(objetivo - suma)} para llegar a ${formatearBs(objetivo)}.`
    : `Suma ${formatearBs(suma)}: sobran ${formatearBs(suma - objetivo)} sobre ${formatearBs(objetivo)}.`;
}

// Importes del reparto escritos en la pantalla (campos rep.<fondo>); vacío = ese fondo no recibe. Devuelve [{fondo, importe en Bs}].
export function leerReparto(f: FormData): Reparto[] {
  const out: Reparto[] = [];
  for (const [k, v] of f.entries()) {
    if (!k.startsWith("rep.") || typeof v !== "string" || v.trim() === "") continue;
    const c = parsearMonto(v);
    if (c === null || c <= 0) throw new Invalida(`Reparto: el importe de ${k.slice(4)} debe ser mayor que cero, con hasta 2 decimales.`, "reparto");
    out.push({ fondo: k.slice(4), importe: c / 100 });
  }
  return out;
}

export function exigirReparto(r: Reparto[], objetivo: number | null) {
  if (r.length < 2) throw new Invalida("Reparto: pon importes en al menos dos fondos.", "reparto");
  if (objetivo !== null && sumaCentavos(r) !== objetivo) throw new Invalida(`Reparto: ${diferencia(sumaCentavos(r), objetivo)}`, "reparto");
}

// Mensajes de la base que una contadora no debería leer tal cual.
export function traducir(e: Invalida, campo: string): Invalida {
  const m = e.message;
  if (/hay operaciones del concepto/.test(m)) return new Invalida("Ya hay cobros de este concepto desde esa fecha, y un precio nuevo no cambia lo ya cobrado. Elige una fecha posterior al último cobro (por ejemplo, mañana).", campo);
  if (/regir después del último asiento|cubriría asientos/.test(m)) return new Invalida("Ya hay asientos contables desde esa fecha. Elige una fecha posterior al último cobro (por ejemplo, mañana).", campo);
  if (/AUX solo se habilita/.test(m)) return new Invalida("La ventanilla solo cobra ingresos o materiales con precio fijo. Quita la ventanilla o cambia a precio fijo.", "ventanilla");
  if (/importe libre no puede repartir/.test(m)) return new Invalida("Este concepto reparte entre fondos: necesita precio fijo.", "cobro");
  const otro = /ya tiene el uso (\w+): quítalo primero/.exec(m);
  if (otro) return new Invalida(`Este concepto ya tiene otro uso («${USOS[otro[1]]?.etiqueta ?? otro[1]}»). Primero elige «Quitar el uso» y guarda; después fija el nuevo.`, "uso");
  if (/ya tiene precio: solo Contabilidad/.test(m)) return new Invalida("Este concepto ya tiene precio: solo Contabilidad pasa su cobro a importe libre o le quita el precio estable.", "cobro");
  if (/tiene operaciones: su naturaleza no cambia/.test(m)) return new Invalida("Este concepto ya tiene cobros: no se puede cambiar su tipo.", "naturaleza");
  if (/reparte por fondo: indica el reparto/.test(m)) return new Invalida("La cuenta de este concepto reparte entre fondos: recarga la página para ver el reparto y vuelve a guardar.", "reparto");
  return new Invalida(m, e.campo ?? campo);
}
