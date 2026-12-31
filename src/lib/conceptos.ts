import { formatearBs, parsearMonto } from "./dinero.ts";
import { Invalida } from "./socios-entrada.ts";

// Reglas de pantalla de /configuracion/conceptos. La base sigue decidiendo; esto solo evita ir y volver por errores previsibles.

export type Concepto = {
  id: string; codigo: string; nombre: string; naturaleza: string; serie: string; fondo: string | null; exige_persona: boolean; activo: boolean;
  importe_libre: boolean; roles_habilitados: string[]; precio_vigente: number | null; tiene_regla: boolean | null; uso: string | null; precio_estable: boolean; requisito: string | null;
};
export type Tarifa = { id: string; concepto: string; vigente_desde: string; precio: number; vigente: boolean; reparto: Reparto[] | null };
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
  frecuencia_camioneta: { etiqueta: "Frecuencia de camionetas", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  frecuencia_anual: { etiqueta: "Frecuencia anual (volquetas)", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  derecho_trabajo: { etiqueta: "Derecho al trabajo (en lugar de la hoja de ruta)", serie: "DT", aplica: ingresoConPrecio, requisito: "un ingreso con precio fijo" },
  ahorro: { etiqueta: "Ahorro", serie: "AH", aplica: (c) => c.naturaleza === "ahorro" && c.importe_libre, requisito: "un ahorro con importe libre" },
  deuda_entrada: { etiqueta: "Deudas: dinero que entra (cobros y préstamos recibidos)", aplica: (c) => c.naturaleza === "cobro_cxc" && c.importe_libre, requisito: "un cobro a cuenta con importe libre" },
  deuda_salida: { etiqueta: "Deudas: dinero que sale (pagos y préstamos entregados)", serie: "EG", aplica: (c) => c.naturaleza === "egreso" && c.importe_libre, requisito: "un egreso con importe libre" },
  banco_comision: { etiqueta: "Banco: comisión que cobra", serie: "EG", aplica: (c) => c.naturaleza === "egreso" && c.importe_libre, requisito: "un egreso con importe libre" },
  banco_interes: { etiqueta: "Banco: interés que abona", aplica: (c) => c.naturaleza === "ingreso_libre" && c.importe_libre, requisito: "un ingreso con importe libre" },
  // Lo pone el sistema y no se reparte desde Configuración: la cuenta la da la categoría del activo.
  activo_compra: { etiqueta: "Compra de activo fijo", serie: "EG", aplica: () => false, requisito: "el concepto que crea el sistema" },
};

// Qué requisito del Canastón paga (o registra) un concepto. La cuota y el Pro-Canastón se cobran por gestión; la multa cuenta mientras se deba.
export const REQUISITOS = { cuota_sindical: "Cuota sindical", pro_canaston: "Pro-Canastón", multa: "Multa" } as const;
export type Requisito = keyof typeof REQUISITOS;
export type RequisitoPago = Exclude<Requisito, "multa">;
export const esRequisitoPago = (r: unknown): r is RequisitoPago => r === "cuota_sindical" || r === "pro_canaston";
export const llevaRequisito = (c: Pick<Concepto, "naturaleza" | "uso">) => !c.uso && (c.naturaleza === "ingreso_libre" || c.naturaleza === "ingreso_restringido");

// Quién puede cobrar un concepto (roles_habilitados). La ficha ofrece tres combinaciones; otro conjunto que ya exista se conserva tal cual.
export const COBRADORES = {
  con: { etiqueta: "Solo Contabilidad", roles: ["CON"] },
  adm_con: { etiqueta: "Contabilidad y Administración", roles: ["ADM", "CON"] },
  ventanilla: { etiqueta: "También ventanilla", roles: ["ADM", "CON", "AUX"] },
} as const;
export type Cobradores = keyof typeof COBRADORES | "otro";
export function cobradoresDe(roles: readonly string[]): Cobradores {
  const k = (Object.keys(COBRADORES) as (keyof typeof COBRADORES)[]).find((x) => {
    const r: readonly string[] = COBRADORES[x].roles;
    return r.length === roles.length && r.every((y) => roles.includes(y));
  });
  return k ?? "otro";
}
// Los roles que se mandan a la base: lo elegido, o los actuales si la elección es «conservar» (o no es ninguna de las tres).
export function rolesDeCobradores(eleccion: string, actuales: readonly string[] | null): string[] {
  if (Object.hasOwn(COBRADORES, eleccion)) return [...COBRADORES[eleccion as keyof typeof COBRADORES].roles];
  return actuales ? [...actuales] : [...COBRADORES.adm_con.roles];
}

// El dinero que sale: egresos y traspasos (la regla de un traspaso se guarda como salida). El mismo criterio que estado_configuracion.
export const sentidoDe = (naturaleza: string): "entrada" | "salida" => (naturaleza === "egreso" || naturaleza === "traspaso" ? "salida" : "entrada");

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

// Una versión posterior de la regla con otra cuenta: en su fecha la cuenta que se guarde hoy se deshace. La primera por fecha (como la base).
export function cuentaProgramada(versiones: Regla[], naturaleza: string, despuesDe: string, cuenta: string): { desde: string; cuenta: string } | null {
  const s = sentidoDe(naturaleza);
  const v = versiones.filter((r) => r.sentido === s && (r.moneda === null || r.moneda === "BOB") && r.desde > despuesDe && cuentaDe(r) && cuentaDe(r) !== cuenta)
    .sort((a, b) => a.desde.localeCompare(b.desde))[0];
  return v ? { desde: v.desde, cuenta: cuentaDe(v)! } : null;
}

// ¿La cuenta elegida da asiento? Una cuenta que exige persona pide persona en el concepto y en la línea; una en dólares no vale con precio en Bs.
export function problemaDeCuenta(c: { requiere_auxiliar: boolean; moneda: string } | undefined, o: { exigePersona: boolean; persona: boolean; importeLibre: boolean }): string | null {
  if (!c) return null;
  if (c.requiere_auxiliar && !o.exigePersona) return "Esta cuenta exige persona en cada asiento, y el concepto no pide el socio o persona al cobrar: actívalo en «Datos del concepto» o elige otra cuenta.";
  if (c.requiere_auxiliar && !o.persona) return "Esta cuenta exige persona en cada asiento: marca «Pedir el socio o persona en el asiento».";
  if (c.moneda !== "BOB" && !o.importeLibre) return "Esta cuenta es en dólares y el concepto cobra un precio en Bs: elige una cuenta en bolivianos.";
  return null;
}

export const cuentaDe = (r: Regla) => r.lineas.find((l) => l.cuenta_codigo)?.cuenta_codigo ?? null;
export const repartoDe = (r: Regla): Reparto[] | null => r.lineas.find((l) => l.fondos?.length)?.fondos ?? null;
export type ModoFondo = "ninguno" | "operacion" | "reparto";
export const modoDeRegla = (r: Regla | undefined): ModoFondo => (!r ? "ninguno" : repartoDe(r) ? "reparto" : r.lineas.some((l) => l.con_fondo) ? "operacion" : "ninguno");
export const centavos = (bs: number) => Math.round(bs * 100);
export const sumaCentavos = (f: Reparto[]) => f.reduce((t, x) => t + centavos(x.importe), 0);

// Lo que le falta a un concepto activo para poder cobrarse (en palabras de contabilidad).
export function faltas(c: Concepto, regla: Regla | undefined): string[] {
  const f: string[] = [];
  if (!regla && c.uso !== "activo_compra") f.push("la cuenta contable");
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
    if (c === null || c <= 0) throw new Invalida(`Reparto: el importe de ${k.slice(4)} debe ser mayor que cero, con hasta 2 decimales (por ejemplo 1234 o 1.234,00).`, "reparto");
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
  if (/hay operaciones del concepto/i.test(m)) return new Invalida("Ya hay cobros de este concepto desde esa fecha, y un precio nuevo no cambia lo ya cobrado. Elige una fecha posterior al último cobro (por ejemplo, mañana).", campo);
  if (/regir después del último asiento|cubriría asientos/.test(m)) return new Invalida("Ya hay asientos contables desde esa fecha. Elige una fecha posterior al último cobro (por ejemplo, mañana).", campo);
  if (/AUX solo se habilita/.test(m)) return new Invalida("La ventanilla solo cobra ingresos o materiales con precio fijo. Quita la ventanilla o cambia a precio fijo.", "ventanilla");
  if (/importe libre no puede repartir/.test(m)) return new Invalida("Este concepto reparte entre fondos: necesita precio fijo.", "cobro");
  const otro = /ya tiene el uso (\w+): quítalo primero/.exec(m);
  if (otro) return new Invalida(`Este concepto ya tiene otro uso («${USOS[otro[1]]?.etiqueta ?? otro[1]}»). Primero elige «Quitar el uso» y guarda; después fija el nuevo.`, "uso");
  if (/Quita o mueve el uso con fijar_uso_concepto/.test(m)) return new Invalida("Este concepto tiene un uso asignado: quítalo primero en el bloque Uso.");
  if (/^la cuenta \S+ exige persona en cada asiento/i.test(m)) return new Invalida(m, "cuenta");
  if (/^la cuenta \S+ es en dólares y el concepto \S+ cobra/i.test(m)) return new Invalida(m, "cuenta");
  if (/^la cuenta \S+ de este concepto exige persona/i.test(m)) return new Invalida(m, "exige_persona");
  if (/^la cuenta \S+ de este concepto es en dólares/i.test(m)) return new Invalida(m, "cobro");
  const prog = /^desde el (\d{2}\/\d{2}\/\d{4}) ya hay programada la cuenta (\S+):/i.exec(m);
  if (prog) return new Invalida(`Marca «Confirmo guardar así»: desde el ${prog[1]} ya está programada la cuenta ${prog[2]} y ese día este cambio se deshace.`, "confirmo");
  if (/reparte distinto en cada línea/.test(m)) return new Invalida(m, "precio");
  if (/ya tiene precio: solo Contabilidad/.test(m)) return new Invalida("Este concepto ya tiene precio: solo Contabilidad pasa su cobro a importe libre o le quita el precio estable.", "cobro");
  if (/tiene operaciones: su naturaleza no cambia/.test(m)) return new Invalida("Este concepto ya tiene cobros: no se puede cambiar su tipo.", "naturaleza");
  if (/reparte por fondo: indica el reparto/.test(m)) return new Invalida("La cuenta de este concepto reparte entre fondos: recarga la página para ver el reparto y vuelve a guardar.", "reparto");
  return new Invalida(m, e.campo ?? campo);
}
