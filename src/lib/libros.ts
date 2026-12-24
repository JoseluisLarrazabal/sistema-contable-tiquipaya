// Libros contables (CTB-06): tipos de lo que devuelve la base, parámetros de la URL y enlaces entre libros. Las cifras vienen hechas de la base
// (una sola fuente para pantalla, impresión y Excel); aquí solo se validan parámetros y se dan formato. Fechas, periodo e importes: los de los reportes.
import { aCentavos } from "./dinero.ts";
import { mensajeDeError } from "./errores.ts";
import { diasInclusive, dinero, validarPeriodo, type Periodo } from "./reportes.ts";

export type ClaveLibro = "diario" | "mayor" | "sumas";

export const LIBROS: Record<ClaveLibro, { titulo: string; corto: string; detalle: string; maxDias: number }> = {
  diario: { titulo: "Libro Diario", corto: "Diario", detalle: "Asientos por fecha", maxDias: 31 },
  mayor: { titulo: "Libro Mayor", corto: "Mayor", detalle: "Una cuenta", maxDias: 366 },
  sumas: { titulo: "Balance de Sumas y Saldos", corto: "Sumas y Saldos", detalle: "Todas las cuentas", maxDias: 366 },
};
// Tope de renglones que la pantalla pinta (la base lo recibe como p_tope y no arma las filas de más). Medido en local, de punta a punta en el navegador:
// 4 mil filas 2,7 s, 12 mil 7,3 s, 50 mil 33 s. Pasado el tope se manda a acortar el periodo o al Excel, que baja todo sin tope.
export const MAX_FILAS_PANTALLA = 15000;
export const CLAVES_LIBRO = Object.keys(LIBROS) as ClaveLibro[];
export const esLibro = (v: string | undefined): v is ClaveLibro => v !== undefined && Object.hasOwn(LIBROS, v);

export const NIVELES = ["Clase", "Grupo", "Subgrupo", "Cuenta", "Subcuenta"] as const;
export const TIPOS_ASIENTO: Record<string, string> = {
  ingreso: "Ingreso", egreso: "Egreso", traspaso: "Traspaso", ajuste: "Ajuste", apertura: "Apertura", cierre: "Cierre", traspaso_plan: "Traspaso de plan",
};
export const tipoAsiento = (t: string) => TIPOS_ASIENTO[t] ?? t;

// ---- lo que devuelve la base (numeric llega como número; la base ya sumó)
export type Pendientes = { cantidad: number; atascadas: number; motivos: { motivo: string; cantidad: number }[]; anuladas: number };
export type Referencia = { id: string; codigo: string; nombre: string };
export type LineaDiario = { n: number; cuenta_id: string; codigo: string; cuenta: string; fondo?: string; persona?: string; glosa?: string; debe: number; haber: number;
  importe_me?: number; tc?: number; coincide?: boolean };
// Número del otro asiento; si es de otro año llega como «12 de 2026», porque los números se repiten cada año.
type NumeroAsiento = number | string;
export type AsientoDiario = { id: string; numero: number; fecha: string; tipo: string; glosa: string; recibo?: string; revierte?: NumeroAsiento; revertido_por?: NumeroAsiento;
  debe: number; haber: number; lineas: LineaDiario[] };
// excede: la base no armó las filas (pasan del tope) y dice cuántas eran en filas; los totales, saldos y avisos vienen igual.
export type Diario = { desde: string; hasta: string; cuenta?: Referencia; fondo?: Referencia; detalle: boolean; excede?: boolean; filas?: number; asientos: AsientoDiario[];
  total: { asientos: number; lineas: number; debe: number; haber: number }; coincidentes?: { debe: number; haber: number }; pendientes: Pendientes };

export type MovimientoMayor = { fecha: string; numero: number; asiento_id: string; tipo: string; glosa: string; recibo?: string | null; revierte?: NumeroAsiento | null; revertido_por?: NumeroAsiento | null;
  fondo?: string | null; persona?: string | null; importe_me?: number | null; tc?: number | null; debe: number; haber: number; saldo: number };
export type Mayor = { desde: string; hasta: string; cuenta: { id: string; codigo: string; nombre: string; naturaleza: "deudora" | "acreedora"; moneda: "BOB" | "USD"; plan: string };
  fondo?: Referencia; persona?: { id: string; nombre: string }; excede?: boolean; filas?: number; saldo_anterior: number; movimientos: MovimientoMayor[]; total: { movimientos: number; debe: number; haber: number }; saldo_final: number; pendientes: Pendientes };

export type CuentaSumas = { id: string; plan: string; codigo: string; nombre: string; nivel: number; naturaleza: "deudora" | "acreedora"; imputable: boolean;
  ant_deudor: number; ant_acreedor: number; debe: number; haber: number; fin_deudor: number; fin_acreedor: number; contrario_ant: boolean; contrario: boolean };
export type Sumas = { desde: string; hasta: string; nivel: number; fondo?: Referencia; cuentas: CuentaSumas[];
  total: { ant_deudor: number; ant_acreedor: number; debe: number; haber: number; fin_deudor: number; fin_acreedor: number }; descuadre: boolean; pendientes: Pendientes };

export type Opciones = { planes: { codigo: string; nombre: string; vigente_desde: string; cuentas: { id: string; codigo: string; nombre: string; activa: boolean }[] }[];
  fondos: Referencia[] };

// ---- parámetros de la URL
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export type Entrada = { libro: ClaveLibro; periodo: Periodo; cuenta?: string; fondo?: string; persona?: string; nivel: number; detalle: boolean; errores: string[]; crudo: { desde?: string; hasta?: string } };
type Param = string | string[] | undefined;
const uno = (v: Param) => (Array.isArray(v) ? v[0] : v)?.trim() || undefined;

// Sin fechas el libro abre en el mes en curso (del 1 a hoy; o el día si ya pasó el tope), no en un solo día: un libro de un día casi nunca es lo que se busca.
// Solo se validan los parámetros que el libro usa: un nivel mal puesto no estorba al Diario ni al Mayor. `crudo`: lo escrito, para que el formulario no lo borre al fallar.
export function leerEntrada(sp: Record<string, Param>, hoy: string): Entrada {
  const l = uno(sp.l);
  const libro: ClaveLibro = esLibro(l) ? l : "diario";
  const desde = uno(sp.desde);
  const hasta = uno(sp.hasta);
  const mes = validarPeriodo(`${hoy.slice(0, 8)}01`, hoy, hoy, LIBROS[libro].maxDias);
  const periodo: Periodo = desde === undefined && hasta === undefined ? (mes.ok ? { ...mes, explicito: false } : mes) : validarPeriodo(desde, hasta, hoy, LIBROS[libro].maxDias);
  const errores: string[] = [];
  const id = (nombre: string, etiqueta: string) => {
    const v = uno(sp[nombre]);
    if (v === undefined) return undefined;
    if (!UUID.test(v)) { errores.push(`La ${etiqueta} pedida no es válida. Elígela de la lista.`); return undefined; }
    return v.toLowerCase();
  };
  const cuenta = libro === "sumas" ? undefined : id("cuenta", "cuenta");
  const fondo = id("fondo", "fondo");
  const persona = libro === "mayor" ? id("persona", "persona") : undefined;
  let nivel = 5;
  if (libro === "sumas") {
    const n = uno(sp.nivel);
    const pedido = n === undefined ? 5 : Number(n);
    if (Number.isInteger(pedido) && pedido >= 1 && pedido <= 5) nivel = pedido;
    else errores.push("El nivel va de 1 a 5.");
  }
  const detalle = libro === "diario" && uno(sp.detalle) === "1";
  return { libro, periodo, cuenta, fondo, persona, nivel, detalle, errores, crudo: { desde, hasta } };
}

// ---- enlaces: lo que se conserva al pasar de un libro a otro
type Filtros = { desde?: string; hasta?: string; cuenta?: string; fondo?: string; persona?: string; nivel?: number; detalle?: boolean };
// Al pasar a un libro con tope menor no se arrastra un periodo que no cabe (el Diario topa en 31 días): abre en su periodo por defecto.
export function rutaLibro(libro: ClaveLibro, f: Filtros = {}): string {
  const q = new URLSearchParams({ l: libro });
  const cabe = f.desde && f.hasta && f.desde <= f.hasta && diasInclusive(f.desde, f.hasta) <= LIBROS[libro].maxDias;
  if (f.desde && f.hasta ? cabe : true) {
    if (f.desde) q.set("desde", f.desde);
    if (f.hasta) q.set("hasta", f.hasta);
  }
  if (f.cuenta && libro !== "sumas") q.set("cuenta", f.cuenta);
  if (f.fondo) q.set("fondo", f.fondo);
  if (libro === "mayor" && f.persona) q.set("persona", f.persona);
  if (libro === "sumas" && f.nivel && f.nivel !== 5) q.set("nivel", String(f.nivel));
  if (libro === "diario" && f.detalle) q.set("detalle", "1");
  return `/contabilidad?${q}`;
}
export const rutaExcel = (libro: ClaveLibro, f: Filtros) => rutaLibro(libro, f).replace("/contabilidad?", "/contabilidad/excel?");
// Sumas y Saldos → el Mayor de una cuenta, con el mismo periodo y fondo. Mayor → el Diario del día del asiento.
export const rutaMayor = (cuenta: string, desde: string, hasta: string, fondo?: string, persona?: string) => rutaLibro("mayor", { desde, hasta, cuenta, fondo, persona });
export const rutaDiarioDia = (fecha: string) => rutaLibro("diario", { desde: fecha, hasta: fecha });

export function atajosLibro(libro: ClaveLibro, hoy: string): { etiqueta: string; desde: string; hasta: string }[] {
  const ayer = new Date(Date.UTC(+hoy.slice(0, 4), +hoy.slice(5, 7) - 1, +hoy.slice(8, 10)) - 86_400_000).toISOString().slice(0, 10);
  const a = [{ etiqueta: "Hoy", desde: hoy, hasta: hoy }, { etiqueta: "Ayer", desde: ayer, hasta: ayer }, { etiqueta: "Este mes", desde: `${hoy.slice(0, 8)}01`, hasta: hoy }];
  return libro === "diario" ? a : [...a, { etiqueta: "Este año", desde: `${hoy.slice(0, 5)}01-01`, hasta: hoy }];
}

// ---- comprobaciones que decide la pantalla con cifras de la base (centavos enteros: nunca se comparan decimales binarios)
export const igual = (a: number, b: number) => aCentavos(a) === aCentavos(b);
export const contrarioMayor = (saldo: number) => aCentavos(saldo) < 0;

export type Aviso = { tipo: "error" | "nota"; texto: string };
// Debe y Haber de lo que sale tienen que coincidir. Con un fondo de por medio solo cuentan sus líneas y puede no cuadrar: es una nota, no un error.
export function avisosDescuadre(libro: "diario" | "sumas", d: Diario | Sumas, hayFondo: boolean): Aviso[] {
  const t = d.total;
  const cuadra = libro === "diario" ? igual(t.debe, (t as Diario["total"]).haber) : !(d as Sumas).descuadre;
  if (cuadra) return [];
  if (libro === "diario") return [{ tipo: "error", texto: `Error del sistema: el Debe (${dinero(t.debe)}) y el Haber (${dinero((t as Diario["total"]).haber)}) de los asientos no coinciden. Avisa a soporte y no uses este libro.` }];
  if (hayFondo) return [{ tipo: "nota", texto: "Con un solo fondo, el Debe y el Haber pueden no coincidir: solo cuentan las líneas de ese fondo." }];
  return [{ tipo: "error", texto: "Error del sistema: el Debe y el Haber, o los saldos Deudor y Acreedor, no coinciden. Avisa a soporte y no uses este libro." }];
}

// Líneas bajo el título de la hoja (pantalla, papel y Excel dicen lo mismo): qué se filtró y cómo leer las cifras.
export function lineasFiltro(libro: ClaveLibro, d: Diario | Mayor | Sumas): string[] {
  const ref = (r: Referencia) => `${r.codigo} · ${r.nombre}`;
  if (libro === "diario") {
    const x = d as Diario;
    return [...(x.cuenta ? [`Cuenta: ${ref(x.cuenta)}`] : []), ...(x.fondo ? [`Fondo: ${ref(x.fondo)}`] : []),
      ...(x.cuenta || x.fondo ? ["Los asientos salen enteros; las líneas que cumplen el filtro van marcadas."] : []),
      x.detalle ? "Cada línea del asiento va por separado." : "Las líneas iguales de un asiento van juntas, con sus importes sumados; «N fondos» dice cuántos fondos juntan."];
  }
  if (libro === "mayor") {
    const x = d as Mayor;
    return [`Cuenta: ${x.cuenta.codigo} · ${x.cuenta.nombre} (${x.cuenta.naturaleza}, plan ${x.cuenta.plan})`,
      ...(x.persona ? [`Persona: ${x.persona.nombre}. Solo cuentan las líneas de esa persona.`] : []),
      ...(x.fondo ? [`Fondo: ${ref(x.fondo)}. Solo cuentan las líneas de ese fondo.`] : []),
      "Un movimiento por asiento: las líneas iguales van juntas, con sus importes sumados."];
  }
  const x = d as Sumas;
  return [...(x.fondo ? [`Fondo: ${ref(x.fondo)}. Solo cuentan las líneas de ese fondo.`] : []), `Hasta el nivel ${x.nivel}: un nivel superior suma sus cuentas hijas.`];
}
export const notaNiveles = (nivel: number) => (nivel < 5 ? "Los niveles van con saldo neto: sus saldos Deudor y Acreedor pueden no sumar el total." : null);

// No es un error del libro ni hay nada que contabilizar: ni el recibo ni su anulación tienen asiento, y por eso la caja y el libro pueden diferir.
export const textoAnuladas = (n: number) => (n === 0 ? null : n === 1 ? "1 recibo se anuló antes de contabilizarse y no tiene asiento." : `${n} recibos se anularon antes de contabilizarse y no tienen asiento.`);

// Un corte por tiempo de la base (57014) es un periodo demasiado grande, no un fallo de guardado.
export const MENSAJE_PERIODO_GRANDE = "El periodo es demasiado grande para generarlo de una vez. Acórtalo e intenta de nuevo.";

export function mensajeLibro(e: { codigo?: string; mensaje: string }) {
  return e.codigo === "57014" ? { mensaje: MENSAJE_PERIODO_GRANDE, esperado: true } : mensajeDeError({ code: e.codigo, message: e.mensaje });
}

export function textoPendientes(p: Pendientes, hasta: string, formatear: (iso: string) => string): string | null {
  if (p.cantidad === 0) return null;
  const s = (n: number, uno: string, varios: string) => `${n} ${n === 1 ? uno : varios}`;
  return `Libro incompleto: ${s(p.cantidad, "operación aún no tiene", "operaciones aún no tienen")} asiento, con fecha hasta el ${formatear(hasta)}. Sus importes no están en este libro.`
    + (p.atascadas > 0 ? ` ${s(p.atascadas, "no se pudo contabilizar", "no se pudieron contabilizar")}.` : "");
}
