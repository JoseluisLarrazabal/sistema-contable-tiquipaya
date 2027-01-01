// Reportes (REP-01 a REP-05): tipos de lo que devuelve la base, periodo y atajos. Las cifras vienen hechas de la base (una sola fuente
// para pantalla, impresión y Excel); aquí solo se validan fechas y se dan formato.
import { fechaReal } from "./fechas.ts";
import { coincide, formatearFecha } from "./buscar.ts";
import { aCentavos, formatearMonto } from "./dinero.ts";

export type ClaveReporte = "ingresos-documento" | "resumen-ingresos" | "caja-ahorro" | "caja-ingresos" | "arqueo" | "nivelaciones";

export const REPORTES: Record<ClaveReporte, { titulo: string; corto: string; maxDias: number; horizontal: boolean }> = {
  "ingresos-documento": { titulo: "Ingresos por documento", corto: "Ingresos por documento", maxDias: 31, horizontal: false },
  "resumen-ingresos": { titulo: "Resumen de ingresos", corto: "Resumen de ingresos", maxDias: 366, horizontal: false },
  "caja-ahorro": { titulo: "Control de ingresos y egresos de la caja de ahorro", corto: "Caja de ahorro", maxDias: 31, horizontal: true },
  "caja-ingresos": { titulo: "Control de ingresos y egresos de caja", corto: "Ingresos y egresos", maxDias: 31, horizontal: true },
  arqueo: { titulo: "Arqueo de caja", corto: "Arqueo", maxDias: 31, horizontal: false },
  nivelaciones: { titulo: "Nivelaciones por periodo", corto: "Nivelaciones", maxDias: 366, horizontal: true },
};
export const CLAVES = Object.keys(REPORTES) as ClaveReporte[];
export const esClave = (v: string | undefined): v is ClaveReporte => v !== undefined && Object.hasOwn(REPORTES, v);

// ---- lo que devuelve la base (numeric llega como número; la base ya sumó)
export type Cifras = { cantidad: number; bs: number; usd: number };
// gestion y precio solo vienen cuando se cobró al precio de una gestión (nivelación, frecuencia anual).
export type Documento = Cifras & { fecha: string; recibo: string; cliente: string | null; anulado: boolean; anula?: string; gestion?: number | null; precio?: number | null };
export const notaGestion = (x: Documento) => (x.gestion && x.precio != null ? `Gestión ${x.gestion} a Bs ${dinero(x.precio)}` : "");
export type Concepto = Cifras & { codigo: string; nombre: string; documentos?: Documento[] };
export type Grupo = Cifras & { grupo: string; nombre: string; conceptos: Concepto[] };
export type Ingresos = { desde: string; hasta: string; grupos: Grupo[]; total: Cifras };

export type CajaPeriodo = { codigo: string; nombre: string; moneda: "BOB" | "USD"; saldo_inicial: number; ingresos: number; egresos: number; anulaciones_previas: number; neto: number; saldo_final: number;
  entregas_recibidas: number; entregas_hechas: number; entregas: { caja: string; recibidas: number; hechas: number }[]; banco?: boolean };
export type Movimiento = { fecha: string; hora: string; caja: string; moneda: "BOB" | "USD"; operacion: string; cliente: string | null; detalle: string | null;
  recibo: string; ingreso: number | null; egreso: number | null; anulado: boolean; anula?: string; conceptos?: string[] };
export type CajaReporte = { tipo: "ingresos" | "ahorro"; desde: string; hasta: string; cajas: CajaPeriodo[]; movimientos: Movimiento[] };

// REP-05: una fila por recibo; semanas solo consta cuando el recibo cobró semanas ya transcurridas.
export type Nivelacion = { fecha: string; recibo: string; placa: string | null; titular: string | null; concepto: string; gestiones: number[];
  semanas: { gestion: number; semana: number }[] | null; cantidad: number; bs: number; usd: number; anulado: boolean; anula: string | null };
// gestion null: la actual. frecuencia: las de antes de que la frecuencia dejara de nivelarse.
export type ResumenNivelacion = { gestion: number | null; frecuencia: boolean; cantidad: number; bs: number; usd: number };
export type Nivelaciones = { desde: string; hasta: string; filas: Nivelacion[]; total: Cifras; resumen?: ResumenNivelacion[] };
export const etiquetaNivelacion = (x: ResumenNivelacion) => `${x.frecuencia ? "Frecuencias" : "Nivelación"}, gestión ${x.gestion ?? "actual"}`;

// Lo pagado desde la ficha de la deuda no pasa por el kardex de cobros, de donde sale el reporte.
export const NOTA_NIVELACIONES = "No incluye las hojas atrasadas que se pagaron en «CxC y CxP», desde la ficha de la deuda.";

// «1-3, 25 de 2026»: las semanas seguidas se juntan. La base las manda ordenadas.
export function textoSemanas(semanas: Nivelacion["semanas"]): string {
  const porGestion = new Map<number, [number, number][]>();
  for (const { gestion, semana } of semanas ?? []) {
    const tramos = porGestion.get(gestion) ?? [];
    const ultimo = tramos.at(-1);
    if (ultimo && ultimo[1] + 1 === semana) ultimo[1] = semana;
    else tramos.push([semana, semana]);
    porGestion.set(gestion, tramos);
  }
  return [...porGestion].map(([g, t]) => `${t.map(([a, b]) => (a === b ? `${a}` : `${a}-${b}`)).join(", ")} de ${g}`).join("; ");
}

// ---- importes: la base manda numeric; se muestra en centavos enteros, sin decimales binarios
export const dinero = (n: number) => formatearMonto(aCentavos(n));
// Celda de importe: vacía si no hay (el reporte actual no rellena con ceros); cero real sí se muestra en los totales.
export const celda = (n: number | null | undefined) => (n == null ? "" : dinero(n));
export const cant = (n: number) => {
  const [ent, dec] = String(Number.isInteger(n) ? n : Number(n.toFixed(4))).split(".");
  return ent.replace(/\B(?=(\d{3})+$)/g, ".") + (dec ? `,${dec}` : "");
};

// El reporte de caja muestra dólares cuando es de ingresos (siempre) o cuando la caja en dólares tiene saldo o movimientos.
export function mostrarUsd(r: CajaReporte): boolean {
  return r.tipo === "ingresos" || r.cajas.some((c) => c.moneda === "USD" && (c.saldo_inicial !== 0 || c.saldo_final !== 0)) || r.movimientos.some((m) => m.moneda === "USD");
}

// Las cajas de una moneda, sumadas. Lo entregado de una a otra entra en una y sale de la otra: se descuenta para no contarlo dos veces.
// entreVarias: también se descuenta a la única caja de su moneda, si en el reporte hay varias de la otra y cambió dinero con ellas.
export function sumarCajas(cajas: CajaPeriodo[], entreVarias = cajas.length > 1): CajaPeriodo | undefined {
  if (!entreVarias || cajas.length === 0) return cajas[0];
  const s = (f: (c: CajaPeriodo) => number) => cajas.reduce((a, c) => a + aCentavos(Number(f(c))), 0) / 100;
  const menos = (a: number, b: number) => (aCentavos(a) - aCentavos(b)) / 100;
  const recibidas = s((c) => c.entregas_recibidas);
  const hechas = s((c) => c.entregas_hechas);
  return { ...cajas[0], saldo_inicial: s((c) => c.saldo_inicial), ingresos: menos(s((c) => c.ingresos), recibidas), egresos: menos(s((c) => c.egresos), hechas),
    anulaciones_previas: s((c) => c.anulaciones_previas), neto: s((c) => c.neto), saldo_final: s((c) => c.saldo_final), entregas_recibidas: recibidas, entregas_hechas: hechas };
}

export const variasCajas = (r: CajaReporte) => (["BOB", "USD"] as const).some((m) => r.cajas.filter((c) => c.moneda === m).length > 1);

// El reporte de algunas cajas. Si queda más de una de una moneda, las entregas se cuentan solo entre las elegidas: lo que fue o vino de una
// que no está es un ingreso o un egreso del reporte. Con una sola, se sigue informando todo lo que entregó y recibió. Los bancos no cuentan
// para esto y conservan todo lo suyo: lo que les entra o sale de una caja es traspaso, esté esa caja elegida o no.
export function soloCajas(r: CajaReporte, codigos: string[]): CajaReporte {
  const dentro = new Set(codigos);
  const suma = (e: CajaPeriodo["entregas"], f: "recibidas" | "hechas") => e.reduce((a, x) => a + (dentro.has(x.caja) ? aCentavos(Number(x[f])) : 0), 0) / 100;
  const elegidas = { ...r, cajas: r.cajas.filter((c) => dentro.has(c.codigo)), movimientos: r.movimientos.filter((m) => dentro.has(m.caja)) };
  if (!variasCajas({ ...elegidas, cajas: elegidas.cajas.filter((c) => !c.banco) })) return elegidas;
  return { ...elegidas, cajas: elegidas.cajas.map((c) => (c.banco ? c : { ...c, entregas_recibidas: suma(c.entregas, "recibidas"), entregas_hechas: suma(c.entregas, "hechas") })) };
}

// Lo que dice la cabecera del reporte: las cajas y bancos elegidos, o todos. Con una sola disponible no hace falta decirlo.
export function textoCajas(elegidas: { nombre: string; tipo?: string }[], disponibles: number, conBancos = false): string | undefined {
  if (elegidas.length === 0) return disponibles > 1 ? (conBancos ? "Cajas y bancos: todos" : "Cajas: todas") : undefined;
  const bancos = elegidas.filter((c) => c.tipo === "banco").length;
  const varias = elegidas.length > 1;
  const que = bancos === 0 ? (varias ? "Cajas" : "Caja") : bancos < elegidas.length ? "Cajas y bancos" : varias ? "Bancos" : "Banco";
  return `${que}: ${elegidas.map((c) => c.nombre).join(", ")}`;
}

// Cada movimiento dice de qué caja o banco es cuando la moneda sola no lo distingue.
export const conColumnaCaja = (r: CajaReporte) => variasCajas(r) || (r.cajas.length > 1 && r.cajas.some((c) => c.banco));

// Un reporte con bancos se lee en dos partes: el efectivo, como siempre, y cada banco aparte. Lo que pasa de la caja al banco (o al revés)
// no es ingreso ni gasto del sindicato: en los bancos va en su columna, fuera de sus ingresos y egresos.
export type Banco = CajaPeriodo & { traspasos: number };
const sinTraspasos = (c: CajaPeriodo): Banco => {
  const r = aCentavos(Number(c.entregas_recibidas)), h = aCentavos(Number(c.entregas_hechas));
  return { ...c, ingresos: (aCentavos(Number(c.ingresos)) - r) / 100, egresos: (aCentavos(Number(c.egresos)) - h) / 100, traspasos: (r - h) / 100 };
};
export function partesCaja(r: CajaReporte) {
  const bancos = r.cajas.filter((c) => c.banco);
  const deBanco = new Set(bancos.map((c) => c.codigo));
  return {
    efectivo: bancos.length === 0 ? r : soloCajas(r, r.cajas.filter((c) => !c.banco).map((c) => c.codigo)),
    bancos: bancos.map(sinTraspasos),
    esBanco: (m: Movimiento) => deBanco.has(m.caja),
  };
}
export function totalBancos(bancos: Banco[], moneda: "BOB" | "USD"): Banco | undefined {
  const de = bancos.filter((b) => b.moneda === moneda);
  if (de.length === 0) return undefined;
  const s = (f: (b: Banco) => number) => de.reduce((a, b) => a + aCentavos(Number(f(b))), 0) / 100;
  return { ...de[0], saldo_inicial: s((b) => b.saldo_inicial), ingresos: s((b) => b.ingresos), egresos: s((b) => b.egresos),
    anulaciones_previas: s((b) => b.anulaciones_previas), traspasos: s((b) => b.traspasos), saldo_final: s((b) => b.saldo_final) };
}

// ---- filtro de los movimientos de caja: no toca los saldos, que son de toda la caja
export const MOSTRAR = { todo: "Todo", ingresos: "Solo ingresos", egresos: "Solo egresos" } as const;
export type FiltroCaja = { mostrar: keyof typeof MOSTRAR; operacion: string; q: string };
export const LARGO_BUSCAR = 60;

// Lo que llega de la URL: un valor desconocido no filtra y los textos se recortan.
export function leerFiltro(mostrar?: string | null, operacion?: string | null, q?: string | null): FiltroCaja {
  return { mostrar: mostrar === "ingresos" || mostrar === "egresos" ? mostrar : "todo", operacion: (operacion ?? "").trim().slice(0, 120), q: (q ?? "").trim().slice(0, LARGO_BUSCAR) };
}
export const parametrosFiltro = (f: FiltroCaja): Record<string, string> => ({ ...(f.mostrar !== "todo" && { mostrar: f.mostrar }), ...(f.operacion && { operacion: f.operacion }), ...(f.q && { q: f.q }) });
export const textoFiltro = (f: FiltroCaja): string | undefined =>
  [f.mostrar !== "todo" && MOSTRAR[f.mostrar], f.operacion && `Recibos con: ${f.operacion}`, f.q && `Buscar: «${f.q}»`].filter(Boolean).join(" · ") || undefined;

// «operacion» solo nombra el primer concepto del recibo («Hoja de ruta (+2)»): se filtra por la lista completa.
const conceptosDe = (m: Movimiento) => (m.conceptos?.length ? m.conceptos : [m.operacion]);
export const opcionesOperacion = (movimientos: Movimiento[], elegida: string) =>
  [...new Set([...movimientos.flatMap(conceptosDe), ...(elegida ? [elegida] : [])])].sort((a, b) => a.localeCompare(b, "es"));
export const NOTA_MEZCLA = "Los recibos con varios conceptos entran enteros: el total incluye también sus otros conceptos.";
export const mezclaConceptos = (f: FiltroCaja, filtrados: Movimiento[]) => f.operacion !== "" && filtrados.some((m) => !m.anulado && conceptosDe(m).length > 1);

export const filtrarCaja = (r: CajaReporte, f: FiltroCaja): Movimiento[] => r.movimientos.filter((m) =>
  (f.mostrar === "todo" || (f.mostrar === "ingresos" ? m.ingreso : m.egreso) != null)
  && (!f.operacion || conceptosDe(m).includes(f.operacion))
  && (!f.q || coincide(`${m.recibo} ${m.cliente ?? ""} ${m.detalle ?? ""}`, f.q)));

export type TotalMovimientos = { moneda: "BOB" | "USD"; ingresos: number; egresos: number; anteriores: number };
// Como los totales de la base: lo anulado no suma, y la anulación de un recibo de antes va aparte, con su signo.
export function totalesMovimientos(movimientos: Movimiento[]): TotalMovimientos[] {
  return (["BOB", "USD"] as const).map((moneda) => {
    const de = movimientos.filter((m) => m.moneda === moneda && !m.anulado);
    const s = (f: (m: Movimiento) => number) => de.reduce((a, m) => a + aCentavos(f(m)), 0) / 100;
    return { moneda, ingresos: s((m) => (m.anula ? 0 : m.ingreso ?? 0)), egresos: s((m) => (m.anula ? 0 : m.egreso ?? 0)), anteriores: s((m) => (m.anula ? m.ingreso ?? -(m.egreso ?? 0) : 0)) };
  }).filter((t) => t.moneda === "BOB" || movimientos.some((m) => m.moneda === "USD"));
}
// Un traspaso filtrado suma como ingreso o egreso: hay que decirlo si se suman varias cajas o si hay bancos, cuya tabla lo pone aparte.
const hayBancos = (r: CajaReporte) => r.cajas.some((c) => c.banco);
export const conTraspasos = (r: CajaReporte, movimientos: Movimiento[]) => (variasCajas(r) || hayBancos(r) || hayNoMarcadas(r)) && movimientos.some((m) => m.detalle?.startsWith("Traspaso "));
export const notaTraspasos = (r: CajaReporte) => hayBancos(r)
  ? "El total de lo filtrado incluye traspasos, que no son ingresos ni egresos del sindicato. La tabla «Bancos» los pone aparte, en la columna «Traspasos»."
  : hayNoMarcadas(r) ? "El total de lo filtrado incluye traspasos, también con cajas o bancos no marcados: no son ingresos ni egresos del sindicato."
  : "Incluye traspasos entre cajas: cuentan en la que entrega y en la que recibe.";

// Con bancos en el reporte, o una sola caja por moneda (las demás quedaron fuera), lo entregado o recibido puede haber ido a un banco.
export const destinoEntregas = (r: CajaReporte) => (hayBancos(r) || !variasCajas(r) ? "otra caja o banco" : "otra caja");
// Lo que las cajas en efectivo depositaron en un banco, o retiraron de él: va dentro de sus egresos o ingresos.
function entregasDelEfectivo(r: CajaReporte, moneda: "BOB" | "USD", con: (codigo: string) => boolean): { depositado: number; retirado: number } {
  const de = r.cajas.filter((c) => !c.banco && c.moneda === moneda).flatMap((c) => c.entregas).filter((e) => con(e.caja));
  const s = (f: "recibidas" | "hechas") => de.reduce((a, e) => a + aCentavos(Number(e[f])), 0) / 100;
  return { depositado: s("hechas"), retirado: s("recibidas") };
}
export function conElBanco(r: CajaReporte, moneda: "BOB" | "USD") {
  const bancos = new Set(r.cajas.filter((c) => c.banco).map((c) => c.codigo));
  return entregasDelEfectivo(r, moneda, (c) => bancos.has(c));
}
// Lo que las cajas en efectivo entregaron a una caja o banco que no está en el reporte (depositado), o recibieron de ella (retirado).
// Con varias cajas va dentro de sus egresos o ingresos; lo de las marcadas no entra aquí, así que no se cuenta dos veces.
const marcadas = (r: CajaReporte) => new Set(r.cajas.map((c) => c.codigo));
export function conNoMarcadas(r: CajaReporte, moneda: "BOB" | "USD") {
  const dentro = marcadas(r);
  return entregasDelEfectivo(r, moneda, (c) => !dentro.has(c));
}
const hayNoMarcadas = (r: CajaReporte) => {
  const dentro = marcadas(r);
  return r.cajas.some((c) => c.entregas.some((e) => !dentro.has(e.caja)));
};
// El total de lo filtrado, sin sumar nunca efectivo con bancos.
export function totalesPorLugar(r: CajaReporte, movimientos: Movimiento[]): (TotalMovimientos & { rotulo: string })[] {
  const { efectivo, bancos, esBanco } = partesCaja(r);
  const de = (filas: Movimiento[], bs: string, us: string) => totalesMovimientos(filas).map((t) => ({ ...t, rotulo: t.moneda === "USD" ? us : bs }));
  return [
    ...(efectivo.cajas.length ? de(movimientos.filter((m) => !esBanco(m)), "Efectivo Bs", "Dólares $us") : []),
    ...(bancos.length ? de(movimientos.filter(esBanco), "Bancos Bs", "Bancos $us") : []),
  ];
}

// ---- arqueo de un periodo: una caja y sus conteos (cada caja va aparte, nunca sumadas)
export type ConteoPeriodo = { conteo_id: string; fecha: string; hora: string; usuario: string | null; esperado: number | string; contado: number | string; diferencia: number | string;
  estado: string; dia: string | null; responsable_nombre: string | null; supervisor_nombre: string | null };
export type ArqueoReporte = { reporte: CajaReporte; del_delegado: boolean; supervisor_nombre: string | null; conteos: ConteoPeriodo[] };
// Lo anulado en el periodo queda a la vista en su lado (no suma); la anulación de un recibo de antes va aparte.
export const partesArqueo = (movimientos: Movimiento[]) => ({
  entradas: movimientos.filter((m) => m.ingreso != null && !m.anula),
  salidas: movimientos.filter((m) => m.egreso != null && !m.anula),
  anteriores: movimientos.filter((m) => m.anula),
});

// ---- periodo
const MS_DIA = 86_400_000;
const aMs = (iso: string) => Date.UTC(Number(iso.slice(0, 4)), Number(iso.slice(5, 7)) - 1, Number(iso.slice(8, 10)));
export const diasInclusive = (desde: string, hasta: string) => Math.round((aMs(hasta) - aMs(desde)) / MS_DIA) + 1;
export const sumarDias = (iso: string, n: number) => new Date(aMs(iso) + n * MS_DIA).toISOString().slice(0, 10);

export type Periodo = { ok: true; desde: string; hasta: string; explicito: boolean } | { ok: false; mensaje: string };

const fmt = formatearFecha;

// Sin fechas: hoy. Solo una: ese día. Nunca futuro, nunca invertido, con el tope del reporte.
// tope: hasta dónde llega la fecha final; solo lo pasa quien mira semanas pagadas por adelantado.
export function validarPeriodo(desde: string | undefined, hasta: string | undefined, hoy: string, maxDias: number, tope = hoy): Periodo {
  const d = desde?.trim() || undefined;
  const h = hasta?.trim() || undefined;
  for (const f of [d, h]) if (f !== undefined && !fechaReal(f)) return { ok: false, mensaje: `La fecha «${f}» no es válida. Usa el formato día/mes/año.` };
  const ini = d ?? h ?? hoy;
  const fin = h ?? d ?? hoy;
  if (ini > fin) return { ok: false, mensaje: `La fecha inicial (${fmt(ini)}) es posterior a la final (${fmt(fin)}).` };
  if (fin > tope) return { ok: false, mensaje: tope === hoy ? `No se pueden pedir fechas futuras: hoy es ${fmt(hoy)}.` : `La fecha final llega como máximo al ${fmt(tope)}.` };
  const n = diasInclusive(ini, fin);
  if (n > maxDias) return { ok: false, mensaje: `Este reporte admite hasta ${maxDias} días y pediste ${n}. Acorta el periodo.` };
  return { ok: true, desde: ini, hasta: fin, explicito: d !== undefined || h !== undefined };
}

export function atajos(hoy: string): { etiqueta: string; desde: string; hasta: string }[] {
  const ayer = sumarDias(hoy, -1);
  return [
    { etiqueta: "Hoy", desde: hoy, hasta: hoy },
    { etiqueta: "Ayer", desde: ayer, hasta: ayer },
    { etiqueta: "Este mes", desde: `${hoy.slice(0, 8)}01`, hasta: hoy },
  ];
}
