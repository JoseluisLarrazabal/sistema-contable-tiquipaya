// Libros contables (CTB-06): tipos de lo que devuelve la base, parámetros de la URL y enlaces entre libros. Las cifras vienen hechas de la base
// (una sola fuente para pantalla, impresión y Excel); aquí solo se validan parámetros y se dan formato. Fechas, periodo e importes: los de los reportes.
import { aCentavos } from "./dinero.ts";
import { mensajeDeError } from "./errores.ts";
import { dinero, sumarDias, validarPeriodo, type Periodo } from "./reportes.ts";

export type ClaveLibro = "diario" | "mayor" | "subcuentas" | "sumas";

export const LIBROS: Record<ClaveLibro, { titulo: string; corto: string; detalle: string; maxDias: number }> = {
  diario: { titulo: "Libro Diario", corto: "Diario", detalle: "Asientos por fecha", maxDias: 366 },
  mayor: { titulo: "Libro Mayor", corto: "Mayor", detalle: "Una cuenta", maxDias: 366 },
  subcuentas: { titulo: "Saldos por subcuenta contable", corto: "Subcuentas", detalle: "Cada socio y vehículo", maxDias: 366 },
  sumas: { titulo: "Balance de Sumas y Saldos", corto: "Sumas y Saldos", detalle: "Todas las cuentas", maxDias: 366 },
};
// El Diario va por páginas de asientos enteros: con 60 mil asientos en el año cada página tarda 0,2 s en la base.
export const ASIENTOS_POR_PAGINA = 100;
// Tope de renglones que la pantalla pinta de una vez: el Mayor (p_tope) y el Diario completo que se prepara para imprimir. Medido en local, de punta a punta
// en el navegador: 4 mil filas 2,7 s, 12 mil 7,3 s, 50 mil 33 s. Pasado el tope se manda a acortar el periodo o al Excel, que baja todo sin tope.
export const MAX_FILAS_PANTALLA = 15000;
// Tope del Diario en Excel: 20 mil asientos ocupan 0,8 GB de memoria al armar el libro (60 mil, 1,9 GB): más que un trimestre lleno. Pasado eso se baja por partes.
export const MAX_ASIENTOS_EXCEL = 20_000;
export const CLAVES_LIBRO = Object.keys(LIBROS) as ClaveLibro[];
export const esLibro = (v: string | undefined): v is ClaveLibro => v !== undefined && Object.hasOwn(LIBROS, v);

export const NIVELES = ["Clase", "Grupo", "Subgrupo", "Cuenta", "Subcuenta"] as const;
export const TIPOS_ASIENTO: Record<string, string> = {
  ingreso: "Ingreso", egreso: "Egreso", traspaso: "Traspaso", ajuste: "Ajuste", apertura: "Apertura", cierre: "Cierre", traspaso_plan: "Traspaso de plan",
};
export const tipoAsiento = (t: string) => TIPOS_ASIENTO[t] ?? t;
export const ORIGENES: Record<string, string> = { automatico: "Automáticos", manual: "Manuales" };
export const MAX_BUSCAR = 80;

// ---- lo que devuelve la base (numeric llega como número; la base ya sumó)
export type Pendientes = { cantidad: number; atascadas: number; motivos: { motivo: string; cantidad: number }[]; anuladas: number };
export type Referencia = { id: string; codigo: string; nombre: string };
export type LineaDiario = { n: number; cuenta_id: string; codigo: string; cuenta: string; fondo?: string; fondo_nombre?: string; persona?: string; subcuenta?: string; glosa?: string; debe: number; haber: number;
  importe_me?: number; tc?: number; coincide?: boolean };
// Número del otro asiento; si es de otro año llega como «12 de 2026», porque los números se repiten cada año.
export type NumeroAsiento = number | string;
export type AsientoDiario = { id: string; numero: number; fecha: string; tipo: string; glosa: string; comprobante?: string; manual?: boolean; revierte?: NumeroAsiento; revertido_por?: NumeroAsiento;
  debe: number; haber: number; lineas: LineaDiario[] };
// pagina y paginas solo vienen si se pidió por páginas; los totales y los avisos son siempre de todo el periodo.
export type Diario = { desde: string; hasta: string; cuenta?: Referencia; fondo?: Referencia; detalle: boolean; pagina?: number; paginas?: number; asientos: AsientoDiario[];
  total: { asientos: number; lineas: number; debe: number; haber: number }; coincidentes?: { debe: number; haber: number }; pendientes: Pendientes };

export type MovimientoMayor = { fecha: string; numero: number; asiento_id: string; tipo: string; glosa: string; glosa_linea?: string | null; comprobante?: string | null; revierte?: NumeroAsiento | null; revertido_por?: NumeroAsiento | null;
  fondo?: string | null; fondo_nombre?: string | null; persona?: string | null; subcuenta?: string | null; importe_me?: number | null; tc?: number | null; debe: number; haber: number; saldo: number };
// excede: la base no armó las filas (pasan del tope) y dice cuántas eran en filas; los totales, saldos y avisos vienen igual.
// personas y vehiculos: los que la cuenta tiene, para acotar el Mayor a uno.
export type Mayor = { desde: string; hasta: string; cuenta: { id: string; codigo: string; nombre: string; naturaleza: "deudora" | "acreedora"; moneda: "BOB" | "USD"; plan: string };
  fondo?: Referencia; subcuenta?: string; sin_placa?: boolean; sin_vehiculo?: boolean; persona?: { id: string; nombre: string }; vehiculo?: { id: string; placa: string }; personas?: { id: string; nombre: string; subcuenta?: string }[]; vehiculos?: { id: string; placa: string }[];
  excede?: boolean; filas?: number; saldo_anterior: number; movimientos: MovimientoMayor[]; total: { movimientos: number; debe: number; haber: number }; saldo_final: number; pendientes: Pendientes };

// Cada persona de una cuenta y, en las de deudas, cada vehículo suyo. subcuenta es el código de la cuenta con el número de la persona y el del vehículo;
// el id SIN_VEHICULO es lo que no corresponde a ninguno: la base lo entiende así también al pedir el Mayor.
export const SIN_VEHICULO = "00000000-0000-0000-0000-000000000000";
export const nombreVehiculo = (v: { id?: string; placa?: string }) => (v.id === SIN_VEHICULO ? "Sin vehículo" : `Placa ${v.placa ?? "sin placa"}`);
type SaldoSub = { id?: string; subcuenta?: string; saldo_anterior: number; debe: number; haber: number; saldo_final: number };
export type Subcuentas = { desde: string; hasta: string; cuenta: Omit<Mayor["cuenta"], "moneda">; fondo?: Referencia; personas: (SaldoSub & { nombre?: string; vehiculos?: (SaldoSub & { placa?: string })[] })[];
  total: { subcuentas: number; saldo_anterior: number; debe: number; haber: number; saldo_final: number }; pendientes: Pendientes };

export type CuentaSumas = { id: string; plan: string; codigo: string; nombre: string; nivel: number; naturaleza: "deudora" | "acreedora"; imputable: boolean;
  ant_deudor: number; ant_acreedor: number; debe: number; haber: number; fin_deudor: number; fin_acreedor: number; contrario_ant: boolean; contrario: boolean };
export type Sumas = { desde: string; hasta: string; nivel: number; fondo?: Referencia; cuentas: CuentaSumas[];
  total: { ant_deudor: number; ant_acreedor: number; debe: number; haber: number; fin_deudor: number; fin_acreedor: number }; descuadre: boolean; pendientes: Pendientes };

export type Opciones = { planes: { codigo: string; nombre: string; vigente_desde: string; cuentas: { id: string; codigo: string; nombre: string; activa: boolean; auxiliar: boolean }[] }[];
  fondos: Referencia[] };

type OtroAsiento = { id: string; numero: number; fecha: string };
export type FichaAsiento = { id: string; numero: number; fecha: string; tipo: string; glosa: string; comprobante?: string; registrado: string; usuario?: string; origen: string; caja?: string; caja_destino?: string;
  respaldo?: string; motivo?: string; contingencia?: boolean; persona?: string; placa?: string; conceptos?: { concepto: string; gestion?: number; semana?: number; importe: number }[];
  revierte?: OtroAsiento; revertido_por?: OtroAsiento; lineas: LineaDiario[] };

// ---- parámetros de la URL
export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// agrupar: junta las líneas de la misma cuenta que solo cambian de fondo. ocultar: sin la columna Fondo. Las dos son de vista: no cambian importes.
// todo: el periodo entero en una sola hoja, para imprimirlo.
export type Vista = { cuenta?: string; fondo?: string; sinFondo?: boolean; nivel?: number; tipo?: string; origen?: string; buscar?: string; agrupar?: boolean; ocultar?: boolean;
  persona?: string; vehiculo?: string };
export type Entrada = Vista & { libro: ClaveLibro; periodo: Periodo; nivel: number; pagina: number; todo: boolean; errores: string[]; crudo: { desde?: string; hasta?: string } };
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
  const diario = libro === "diario";
  const mayor = libro === "mayor";
  const elegido = (nombre: string, lista: Record<string, string>, mensaje: string) => {
    const v = diario ? uno(sp[nombre]) : undefined;
    if (v === undefined || Object.hasOwn(lista, v)) return v;
    errores.push(mensaje);
    return undefined;
  };
  const cuenta = libro === "sumas" ? undefined : id("cuenta", "cuenta");
  const sinFondo = diario && uno(sp.fondo) === "sin";
  const fondo = sinFondo ? undefined : id("fondo", "fondo");
  const tipo = elegido("tipo", TIPOS_ASIENTO, "El tipo de asiento pedido no existe. Elígelo de la lista.");
  const origen = elegido("origen", ORIGENES, "El origen es automático o manual.");
  const buscar = diario ? uno(sp.buscar)?.slice(0, MAX_BUSCAR) : undefined;
  const persona = mayor ? id("persona", "persona") : undefined;
  const vehiculo = mayor ? id("vehiculo", "placa") : undefined;
  let nivel = 5;
  if (libro === "sumas") {
    const n = uno(sp.nivel);
    const pedido = n === undefined ? 5 : Number(n);
    if (Number.isInteger(pedido) && pedido >= 1 && pedido <= 5) nivel = pedido;
    else errores.push("El nivel va de 1 a 5.");
  }
  const p = Number(uno(sp.pagina) ?? 1);
  const pagina = diario && Number.isInteger(p) && p > 0 && p < 1_000_000 ? p : 1; // una página de más abre la última: lo resuelve la base
  return { libro, periodo, cuenta, fondo, sinFondo, tipo, origen, buscar, persona, vehiculo, nivel, agrupar: diario && uno(sp.agrupar) === "1", ocultar: diario && uno(sp.ocultar) === "1",
    pagina, todo: diario && uno(sp.todo) === "1", errores, crudo: { desde, hasta } };
}

// ---- enlaces: lo que se conserva al pasar de un libro a otro
type Filtros = Vista & { desde?: string; hasta?: string; pagina?: number; todo?: boolean };
export function rutaLibro(libro: ClaveLibro, f: Filtros = {}): string {
  const q = new URLSearchParams({ l: libro });
  const pon = (k: string, v: string | number | false | undefined) => { if (v) q.set(k, String(v)); };
  pon("desde", f.desde);
  pon("hasta", f.hasta);
  if (libro !== "sumas") pon("cuenta", f.cuenta);
  pon("fondo", f.fondo ?? (libro === "diario" && f.sinFondo && "sin"));
  if (libro === "sumas" && f.nivel !== 5) pon("nivel", f.nivel);
  if (libro === "mayor") { pon("persona", f.persona); pon("vehiculo", f.vehiculo); }
  if (libro === "diario") {
    pon("tipo", f.tipo);
    pon("origen", f.origen);
    pon("buscar", f.buscar);
    pon("agrupar", f.agrupar && 1);
    pon("ocultar", f.ocultar && 1);
    pon("pagina", (f.pagina ?? 1) > 1 && f.pagina);
    pon("todo", f.todo && 1);
  }
  return `/contabilidad?${q}`;
}
export const rutaExcel = (libro: ClaveLibro, f: Filtros) => rutaLibro(libro, f).replace("/contabilidad?", "/contabilidad/excel?");
// Sumas y Saldos → el Mayor de una cuenta, con el mismo periodo y fondo.
export const rutaMayor = (cuenta: string, desde: string, hasta: string, fondo?: string) => rutaLibro("mayor", { desde, hasta, cuenta, fondo });
export const rutaSubcuenta = (cuenta: string, desde: string, hasta: string, fondo?: string, persona?: string, vehiculo?: string) => rutaLibro("mayor", { desde, hasta, cuenta, fondo, persona, vehiculo });
export const rutaAsiento = (id: string) => `/contabilidad/asientos/${id}`;
// Al asiento de un recibo, con el id de su operación o su número con año.
export const rutaRecibo = (recibo: string) => `/recibos?n=${encodeURIComponent(recibo)}`;
// «HR 000123» o «HR 000123 (2026)», como sale en las listas, con el año de su fecha: HR-2026-000123.
export const reciboConAnio = (recibo: string, fecha: string) => recibo.replace(/^(\S+) (\d+).*$/, `$1-${fecha.slice(0, 4)}-$2`);
// Desde otra pantalla que solo sabe el código de la cuenta: la página busca la del plan vigente.
export const rutaMayorCodigo = (codigo: string, persona?: string) => `/contabilidad?${new URLSearchParams({ l: "mayor", codigo, ...(persona && { persona }) })}`;

export function atajosLibro(hoy: string): { etiqueta: string; desde: string; hasta: string }[] {
  const ayer = sumarDias(hoy, -1);
  return [{ etiqueta: "Hoy", desde: hoy, hasta: hoy }, { etiqueta: "Ayer", desde: ayer, hasta: ayer }, { etiqueta: "Este mes", desde: `${hoy.slice(0, 8)}01`, hasta: hoy },
    { etiqueta: "Toda la gestión", desde: `${hoy.slice(0, 5)}01-01`, hasta: hoy }];
}

// ---- gestión y periodo: la gestión contable es el año de la fecha contable (una hoja de 2027 cobrada en diciembre de 2026 está en el Diario de 2026)
const MESES = ["Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio", "Agosto", "Septiembre", "Octubre", "Noviembre", "Diciembre"];
export type OpcionPeriodo = { clave: string; etiqueta: string; desde: string; hasta: string };
// La gestión completa, sus trimestres y sus meses. Lo que todavía no llegó no se ofrece y el periodo en curso termina hoy.
export function periodosGestion(anio: number, hoy: string): OpcionPeriodo[] {
  const tramo = (clave: string, etiqueta: string, m1: number, m2: number): OpcionPeriodo => {
    const fin = new Date(Date.UTC(anio, m2, 0)).toISOString().slice(0, 10);
    return { clave, etiqueta, desde: `${anio}-${String(m1).padStart(2, "0")}-01`, hasta: fin > hoy ? hoy : fin };
  };
  return [tramo("todo", "Toda la gestión", 1, 12), ...[1, 2, 3, 4].map((t) => tramo(`t${t}`, `${t}.º trimestre`, t * 3 - 2, t * 3)), ...MESES.map((m, i) => tramo(`m${i + 1}`, m, i + 1, i + 1))]
    .filter((o) => o.desde <= hoy);
}
// Qué opción es el periodo que se ve. El mes gana si coinciden (en enero, el mes, el trimestre y la gestión son las mismas fechas).
// Con una fecha a medio escribir, el año es el de hoy.
export const anioDe = (fecha: string, hoy: string) => Number((/^[12]\d{3}-/.test(fecha) ? fecha : hoy).slice(0, 4));
export const clavePeriodo = (desde: string, hasta: string, hoy: string) =>
  periodosGestion(anioDe(desde, hoy), hoy).findLast((o) => o.desde === desde && o.hasta === hasta)?.clave ?? "fechas";
export const textoGestion = (desde: string, hasta: string) => {
  const [a, b] = [desde.slice(0, 4), hasta.slice(0, 4)];
  return a === b ? `Gestión contable ${a}` : `Gestiones contables ${a} y ${b}`;
};

export const numeroAsiento = (n: NumeroAsiento) => String(n).replace(/^\d+/, (d) => d.padStart(6, "0"));

// ---- comprobaciones que decide la pantalla con cifras de la base (centavos enteros: nunca se comparan decimales binarios)
export const igual = (a: number, b: number) => aCentavos(a) === aCentavos(b);
export const contrarioMayor = (saldo: number) => aCentavos(saldo) < 0;
// El saldo viene según la naturaleza de la cuenta: positivo está de su lado y negativo, del contrario. D deudor, A acreedor.
export const ladoSaldo = (saldo: number, naturaleza: "deudora" | "acreedora") => (igual(saldo, 0) ? "" : (saldo > 0) === (naturaleza === "deudora") ? "D" : "A");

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
export function lineasFiltro(libro: ClaveLibro, d: Diario | Mayor | Subcuentas | Sumas, v: Vista = {}): string[] {
  const ref = (r: Referencia) => `${r.codigo} · ${r.nombre}`;
  if (libro === "diario") {
    const x = d as Diario;
    return [...(x.cuenta ? [`Cuenta: ${ref(x.cuenta)}`] : []), ...(x.fondo ? [`Fondo: ${ref(x.fondo)}`] : []), ...(v.sinFondo ? ["Solo asientos sin fondo"] : []),
      ...(v.tipo ? [`Tipo: ${tipoAsiento(v.tipo)}`] : []), ...(v.origen ? [`Solo asientos ${ORIGENES[v.origen].toLowerCase()}`] : []), ...(v.buscar ? [`Búsqueda: «${v.buscar}»`] : []),
      ...(x.cuenta || x.fondo || v.sinFondo || v.tipo || v.origen || v.buscar ? ["No es el libro completo: solo los asientos que cumplen el filtro, cada uno entero."] : []),
      ...(x.detalle ? [] : ["Fondos agrupados: las líneas de una misma cuenta van juntas, con sus importes sumados."])];
  }
  if (libro === "mayor") {
    const x = d as Mayor;
    return [...(x.subcuenta ? [`Subcuenta contable: ${x.subcuenta}`] : []), ...(x.persona ? [`Persona: ${x.persona.nombre}. Solo cuentan sus movimientos.`] : []), ...(x.vehiculo ? [`Vehículo: placa ${x.vehiculo.placa}. Solo cuentan sus movimientos.`] : []),
      ...(x.sin_placa ? ["Sin vehículo. Solo cuentan los movimientos que no son de ninguno."] : []),
      ...(x.fondo ? [`Fondo: ${ref(x.fondo)}. Solo cuentan las líneas de ese fondo.`] : [])];
  }
  if (libro === "subcuentas") {
    const x = d as Subcuentas;
    return x.fondo ? [`Fondo: ${ref(x.fondo)}. Solo cuentan las líneas de ese fondo.`] : [];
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
