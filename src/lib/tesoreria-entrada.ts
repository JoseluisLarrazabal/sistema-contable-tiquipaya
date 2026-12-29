import { formatearPlaca, type Fila } from "./buscar.ts";
import { conCaja } from "./cajas-cobro.ts";
import { aBs, parsearMonto } from "./dinero.ts";
import { bienFormado, MALOS, MALOS_GLOSA, MAX_IMPORTE, MIN_IMPORTE, s } from "./egresos-entrada.ts";
import { Invalida, UUID } from "./socios-entrada.ts";

// Validación de las pantallas de ahorro, traspasos y tipo de cambio. La misma función corre en el navegador (aviso temprano) y en el Server Action
// (frontera de confianza); la base decide las reglas de negocio (saldo, tasa, caja, rol).
export type Moneda = "BOB" | "USD";
export const MONEDA_TEXTO: Record<Moneda, string> = { BOB: "Bs", USD: "USD" };
export const esMoneda = (m: unknown): m is Moneda => m === "BOB" || m === "USD";
const mal = (campo: string, error: string) => ({ ok: false as const, campo, error });

// ---------------------------------------------------------------- el vehículo que ahorra
// Cómo se nombra el vehículo de un saldo; sin vehículo: lo que viene de la apertura.
export function vehiculoDelAhorro(v: { vehiculo_id: string | null; placa: string | null; movil?: string | null; linea?: string | null }): string {
  if (!v.vehiculo_id) return "Sin vehículo";
  return [v.placa && formatearPlaca(v.placa), v.movil && `Móvil ${v.movil}`, v.linea && `Línea ${v.linea}`].filter(Boolean).join(" · ") || "Sin placa";
}
// anterior: hoy otra persona es titular del vehículo; baja: dado de baja sin otro titular.
export const estadoDelVehiculo = (s: { anterior: boolean; baja?: boolean }) => (s.anterior ? "titular anterior" : s.baja ? "dado de baja" : "");
// La fila del buscador, si sirve: hoy solo un vehículo de hoja de ruta en servicio; con un papel del talonario también uno dado de baja
// (vale si la baja es posterior al papel); al corregir un depósito, cualquier vehículo. La base lo vuelve a exigir.
export type VehiculoElegido = { persona_id: string; vehiculo_id: string; nombre: string; codigo: string; texto: string };
export function vehiculoElegido(x: Fila, admite: "hoy" | "papel" | "cualquiera" = "hoy"): VehiculoElegido | null {
  if (!x.vehiculo_id || (admite !== "cualquiera" && (x.modalidad !== "hoja_ruta" || (admite === "hoy" && x.baja_fecha)))) return null;
  const vehiculo = vehiculoDelAhorro({ vehiculo_id: x.vehiculo_id, placa: x.placa_actual ?? x.placa_coincidente, linea: x.linea });
  return { persona_id: x.persona_id, vehiculo_id: x.vehiculo_id, nombre: x.nombre, codigo: x.persona_codigo, texto: `${x.nombre} · Cód. ${x.persona_codigo} · ${vehiculo}` };
}

// ---------------------------------------------------------------- ahorro sin hoja
// motivo: solo cuando la recepción de ahorros está cerrada; lo exige la base.
export type EntradaAhorro = { persona: string; vehiculo: string; importe: string; moneda: string; motivo: string; caja: string };
export const AHORRO_VACIO: EntradaAhorro = { persona: "", vehiculo: "", importe: "", moneda: "BOB", motivo: "", caja: "" };
export type AhorroValido = { ok: true; datos: Record<string, unknown>; importe: number } | ReturnType<typeof mal>;

export function validarAhorro(e: EntradaAhorro): AhorroValido {
  const persona = s(e.persona).trim(), vehiculo = s(e.vehiculo).trim();
  if (!UUID.test(persona) || !UUID.test(vehiculo)) return mal("persona", "Elige de la lista el vehículo que ahorra.");
  if (!esMoneda(e.moneda)) return mal("moneda", "Elige la moneda.");
  const importe = importeAhorro(e.importe);
  if (typeof importe === "string") return mal("importe", importe);
  const motivo = s(e.motivo).trim();
  if (motivo && (motivo.length < 3 || motivo.length > 200)) return mal("motivo", "Escribe el motivo (de 3 a 200 caracteres).");
  if (MALOS.test(motivo) || !bienFormado(motivo)) return mal("motivo", "El motivo contiene caracteres no permitidos.");
  return { ok: true, importe, datos: { persona_id: persona, vehiculo_id: vehiculo, importe: aBs(importe), moneda: e.moneda, ...(motivo ? { motivo } : {}), ...conCaja(e.caja) } };
}

// En centavos, o el motivo por el que no vale.
function importeAhorro(t: string): number | string {
  const importe = parsearMonto(s(t));
  if (importe === null || importe <= 0) return "El importe debe ser un monto como 20, 20,50 o 1.234,00.";
  if (importe < MIN_IMPORTE) return "El importe mínimo es 0,10.";
  if (importe > MAX_IMPORTE) return "El importe no puede pasar de 999.999,99.";
  return importe;
}

// ---------------------------------------------------------------- devolución de ahorros
export const MOTIVOS_DEVOLUCION = { venta_linea: "Venta de la línea", salud: "Emergencia de salud" } as const;
export type EntradaDevolucion = { persona: string; vehiculo: string; moneda: string; importe: string; tipo: string; motivo: string; carta: string; caja: string };
export const DEVOLUCION_VACIA: EntradaDevolucion = { persona: "", vehiculo: "", moneda: "BOB", importe: "", tipo: "ordinaria", motivo: "", carta: "", caja: "" };

export function validarDevolucion(e: EntradaDevolucion): { ok: true; datos: Record<string, unknown> } | ReturnType<typeof mal> {
  const persona = s(e.persona).trim();
  const vehiculo = s(e.vehiculo).trim(); // "": el saldo «Sin vehículo»
  if (!UUID.test(persona) || (vehiculo && !UUID.test(vehiculo)) || !esMoneda(e.moneda)) return mal("persona", "Elige al socio de la lista.");
  if (e.tipo !== "ordinaria" && e.tipo !== "anticipada") return mal("tipo", "Elige el tipo de devolución.");
  const importe = importeAhorro(e.importe);
  if (typeof importe === "string") return mal("importe", importe);
  const datos = { persona_id: persona, vehiculo_id: vehiculo || null, moneda: e.moneda, importe: aBs(importe), tipo: e.tipo, ...conCaja(e.caja) };
  if (e.tipo === "ordinaria") return { ok: true, datos };
  if (!Object.hasOwn(MOTIVOS_DEVOLUCION, s(e.motivo))) return mal("motivo", "Elige el motivo.");
  const carta = s(e.carta).trim();
  if (carta.length < 3 || carta.length > 200) return mal("carta", "Escribe la fecha o el número de la carta (de 3 a 200 caracteres).");
  if (MALOS.test(s(e.carta)) || !bienFormado(s(e.carta))) return mal("carta", "La carta contiene caracteres no permitidos.");
  return { ok: true, datos: { ...datos, motivo: e.motivo, carta } };
}

// Por nombre, código, placa o móvil, sin acentos ni mayúsculas; cada palabra tiene que estar.
const plano = (t: string) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
export function filtrarSocios<T extends { persona: string; codigo?: string | null; persona_codigo?: string | null; placa?: string | null; movil?: string | null }>(socios: T[], busca: string): T[] {
  const palabras = plano(busca).split(/\s+/).filter(Boolean);
  return palabras.length === 0 ? socios : socios.filter((x) => { const t = plano([x.persona, x.codigo, x.persona_codigo, x.placa, x.movil].filter(Boolean).join(" ")); return palabras.every((w) => t.includes(w)); });
}

// ---------------------------------------------------------------- traspasos
// lado: el dinero de ahorro (cajas de ahorro y banco de ahorros) no se cruza con el resto.
export type CajaTraspaso = { codigo: string; nombre: string; tipo: string; moneda: Moneda; lado: "general" | "ahorro" };
export type EntradaTraspaso = { origen: string; destino: string; importe: string; recibido: string; referencia: string; glosa: string };
export const TRASPASO_VACIO: EntradaTraspaso = { origen: "", destino: "", importe: "", recibido: "", referencia: "", glosa: "" };
export type TraspasoValido = { ok: true; datos: Record<string, unknown>; importe: number; recibido: number | null } | ReturnType<typeof mal>;

// `cajas` trae las que se ofrecen en la pantalla; la base repite la regla de los lados.
export function validarTraspaso(e: EntradaTraspaso, cajas: CajaTraspaso[]): TraspasoValido {
  const o = cajas.find((c) => c.codigo === s(e.origen).trim());
  const d = cajas.find((c) => c.codigo === s(e.destino).trim());
  if (!o) return mal("origen", "Elige la caja de donde sale el dinero.");
  if (!d) return mal("destino", "Elige la caja a donde llega el dinero.");
  if (o.codigo === d.codigo) return mal("destino", "El origen y el destino son la misma caja.");
  if (o.lado !== d.lado) return mal("destino", "El ahorro es dinero de los socios en custodia: solo se mueve entre cajas de ahorro y el banco de ahorros.");
  const importe = parsearMonto(s(e.importe));
  if (importe === null || importe <= 0) return mal("importe", "El importe debe ser un monto como 500, 500,50 o 1.234,00.");
  if (importe < MIN_IMPORTE) return mal("importe", "El importe mínimo es 0,10.");
  if (importe > MAX_IMPORTE) return mal("importe", "El importe no puede pasar de 999.999,99.");
  let recibido: number | null = null;
  if (o.moneda !== d.moneda) {
    recibido = parsearMonto(s(e.recibido));
    if (recibido === null || recibido <= 0) return mal("recibido", `Escribe cuánto se recibe en ${MONEDA_TEXTO[d.moneda]}: las cajas son de distinta moneda.`);
    if (recibido > MAX_IMPORTE) return mal("recibido", "El importe recibido no puede pasar de 999.999,99.");
    if (Math.round(tasaReal(o.moneda, d.moneda, importe, recibido)! * 1e6) === 0) return mal("recibido", "Con esos importes la tasa real sería cero Bs por dólar: revisa los importes.");
  }
  const referencia = s(e.referencia).trim();
  const conBanco = o.tipo === "banco" || d.tipo === "banco";
  if (conBanco && !referencia) return mal("referencia", "Escribe la referencia: el número de la boleta o de la transferencia del banco.");
  if (referencia.length > 200) return mal("referencia", "La referencia admite hasta 200 caracteres.");
  if (MALOS.test(s(e.referencia)) || !bienFormado(s(e.referencia))) return mal("referencia", "La referencia contiene caracteres no permitidos.");
  const glosa = s(e.glosa).trim();
  if (!glosa) return mal("glosa", "Escribe la glosa: para qué es este traspaso.");
  if (glosa.length > 500) return mal("glosa", "La glosa admite hasta 500 caracteres.");
  if (MALOS_GLOSA.test(s(e.glosa)) || !bienFormado(s(e.glosa))) return mal("glosa", "La glosa contiene caracteres no permitidos.");
  return {
    ok: true, importe, recibido,
    datos: { origen: o.codigo, destino: d.codigo, importe: aBs(importe), ...(recibido !== null ? { recibido: aBs(recibido) } : {}), ...(referencia ? { referencia } : {}), glosa },
  };
}

// Una tasa completa, hasta 6 decimales y sin ceros de relleno: 6,96 · 6,965517 · 7.
export const tasaTexto = (v: number | string) => String(Number(Number(v).toFixed(6))).replace(".", ",");
// Para una tasa que no es la del día: «11,60, del 25/12». `de`: la fecha (ISO) de la que viene.
export const tasaDe = (v: number | string, de: string) => `${tasaTexto(v)}, del ${de.slice(8, 10)}/${de.slice(5, 7)}`;

// Tasa real de un cambio en Bs por dólar (solo para mostrarla; la que vale la calcula la base). null si no es un cambio.
export function tasaReal(o: Moneda, d: Moneda, importe: number | null, recibido: number | null): number | null {
  if (o === d || !importe || !recibido) return null;
  const bs = o === "BOB" ? importe : recibido;
  const usd = o === "BOB" ? recibido : importe;
  return bs / usd;
}

// ---------------------------------------------------------------- tipo de cambio (formulario con FormData)
export const FUENTES = { BCB: "Banco Central (BCB)", manual: "Otra fuente" } as const;

// Un decimal con punto o coma, hasta 6 decimales: 6,96 o 6.96. Sin separador de miles (la tasa nunca pasa de 1000).
export function tasa(f: FormData, k: string): number {
  const t = s(f.get(k)).trim().replace(",", ".");
  if (!/^\d{1,4}(\.\d{1,6})?$/.test(t) || Number(t) <= 0 || Number(t) > 1000) throw new Invalida("La tasa debe ser un número como 11,68, mayor que cero y hasta 6 decimales.", k);
  return Number(t);
}

export function fuenteTasa(f: FormData, k: string): keyof typeof FUENTES {
  const v = s(f.get(k));
  if (!Object.hasOwn(FUENTES, v)) throw new Invalida("Elige la fuente de la tasa.", k);
  return v as keyof typeof FUENTES;
}
