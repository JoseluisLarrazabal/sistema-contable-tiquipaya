// Bitácora para quien audita (AUD-02): filtros de la URL, enlaces y cómo se lee cada fila de public.actividad. La base ya filtra por rol y traduce los cambios de datos.
import { enmascarar, formatearFecha } from "./buscar.ts";
import { aCentavos, formatearMonto } from "./dinero.ts";
import { fechaReal } from "./fechas.ts";
import { rutaAsiento } from "./libros.ts";
import { sumarDias } from "./reportes.ts";

export type Cambio = { campo: string; antes: string | null; despues: string | null };
export type Fila = {
  clave: string; tipo: "dinero" | "anulacion" | "asiento" | "impresion" | "cambio";
  fecha: string; hora: string; usuario: string;
  // dinero, anulación, asiento e impresión
  que?: string; recibo?: string; numero?: number; fecha_asiento?: string; concepto?: string | null; persona?: string | null; placa?: string | null; caja?: string | null;
  importe?: number | null; moneda?: string | null; fecha_contable?: string | null; asiento_id?: string | null;
  talonario?: boolean; cobrado_por?: string | null; anulado?: boolean; copia?: boolean; anulacion?: boolean;
  // cambios de datos
  accion?: string; objeto?: string; registro?: string | null; cambios?: Cambio[]; autorizado_por?: string | null; persona_id?: string | null; vehiculo_id?: string | null;
  motivo?: string | null;
};
export type Pagina = { filas: Fila[]; hay_mas: boolean; siguiente: string | null };
export type Resumen = {
  monedas: { moneda: string; entro: number; salio: number; anulado: number; traspasado: number; apertura: number }[];
  tipos: Record<"dinero" | "anulaciones" | "asientos" | "impresiones" | "cambios", number>;
  total: number; otra_fecha: number;
};
export type Opciones = { modulos: string[]; personas: { id: string; correo: string; rol: string | null }[]; primera: string | null; oculto: string[]; impresiones: boolean };

export const TIPOS = { dinero: "Movimientos de dinero", anulaciones: "Anulaciones", asientos: "Asientos y contabilizaciones", impresiones: "Impresiones de recibos", eliminados: "Datos eliminados" };

export type Filtros = { desde?: string; hasta?: string; usuario?: string; tipo?: string; q?: string; cursor?: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Param = string | string[] | undefined;
const uno = (v: Param) => (Array.isArray(v) ? v[0] : v)?.trim() || undefined;

export function leerFiltros(sp: Record<string, Param>, hoy: string): { filtros: Filtros; errores: string[] } {
  const errores: string[] = [];
  const filtros: Filtros = {};
  for (const k of ["desde", "hasta"] as const) {
    const f = uno(sp[k]);
    if (f === undefined) continue;
    if (!fechaReal(f)) errores.push(`La fecha «${f}» no es válida.`);
    else if (f > hoy) errores.push(`El ${formatearFecha(f)} todavía no llega: hoy es ${formatearFecha(hoy)}.`);
    else filtros[k] = f;
  }
  const { desde, hasta = hoy } = filtros;
  if (desde && desde > hasta) errores.push("La fecha «Desde» es posterior a la fecha «Hasta».");
  const u = uno(sp.u);
  if (u !== undefined) {
    if (UUID.test(u)) filtros.usuario = u.toLowerCase();
    else errores.push("La persona pedida no es válida. Elígela de la lista.");
  }
  const t = uno(sp.t);
  if (t !== undefined) {
    if (Object.hasOwn(TIPOS, t) || (t.startsWith("m:") && t.length <= 82)) filtros.tipo = t;
    else errores.push("El filtro «Qué» no es válido. Elígelo de la lista.");
  }
  const q = uno(sp.q);
  if (q !== undefined) {
    if (q.length < 3 || q.length > 80) errores.push("Para buscar escribe de 3 a 80 letras o números.");
    filtros.q = q.slice(0, 80);
  }
  filtros.cursor = uno(sp.c)?.slice(0, 80); // opaco: la base lo comprueba
  return { filtros, errores };
}

// Sin fechas, hoy. Con solo «Hasta», todo lo anterior.
export const periodo = (f: Filtros, hoy: string) => ({ desde: f.desde ?? (f.hasta ? null : hoy), hasta: f.hasta ?? hoy });

export const argumentos = (f: Filtros, hoy: string) => {
  const { desde, hasta } = periodo(f, hoy);
  return { p_desde: desde, p_hasta: hasta, p_usuario: f.usuario ?? null, p_tipo: f.tipo ?? null, p_texto: f.q ?? null };
};

export function rutaBitacora(f: Filtros, base = "/bitacora"): string {
  const s = new URLSearchParams();
  for (const [k, v] of [["desde", f.desde], ["hasta", f.hasta], ["u", f.usuario], ["t", f.tipo], ["q", f.q], ["c", f.cursor]] as const) if (v !== undefined) s.set(k, v);
  return `${base}${s.size ? `?${s}` : ""}`;
}

// Los atajos conservan los demás filtros y vuelven al comienzo. `activo` es el primero cuyo período es el que se está viendo.
export function atajos(f: Filtros, hoy: string, primera: string | null) {
  const ayer = sumarDias(hoy, -1);
  const actual = periodo(f, hoy);
  const lista = [["Hoy", hoy, hoy], ["Ayer", ayer, ayer], ["Este mes", `${hoy.slice(0, 8)}01`, hoy], ["Todo", primera ?? hoy, hoy]];
  const activo = lista.findIndex(([, d, h]) => actual.desde === d && actual.hasta === h);
  return lista.map(([etiqueta, desde, hasta], i) => ({ etiqueta, activo: i === activo,
    ruta: rutaBitacora({ ...f, cursor: undefined, desde: etiqueta === "Hoy" ? undefined : desde, hasta: etiqueta === "Hoy" ? undefined : hasta }) }));
}

export function vacio(f: Filtros, hoy: string): string {
  const { desde, hasta } = periodo(f, hoy);
  const cuando = desde === hasta ? `el ${formatearFecha(hasta)}` : desde ? `entre el ${formatearFecha(desde)} y el ${formatearFecha(hasta)}` : `hasta el ${formatearFecha(hasta)}`;
  return f.usuario || f.tipo || f.q ? `Nada coincide con los filtros ${cuando}.` : `No hubo actividad ${cuando}.`;
}

const COSA: Record<string, string> = { cobro: "el cobro", egreso: "el egreso", traspaso: "el traspaso", apertura: "el saldo de apertura" };
const VERBO: Record<string, string> = { cobro: "Cobró", egreso: "Pagó", traspaso: "Traspasó", apertura: "Cargó el saldo de apertura" };
const ASIENTO: Record<string, string> = { ingreso: "ingreso", egreso: "egreso", traspaso: "traspaso", ajuste: "ajuste", apertura: "apertura", cierre: "cierre", traspaso_plan: "cambio de plan" };
const asientoNumero = (f: Fila) => `el asiento N.º ${f.numero} del ${formatearFecha(f.fecha_asiento!)}`;

export function queHizo(f: Fila): string {
  switch (f.tipo) {
    case "dinero": return `${VERBO[f.que!]} · ${f.recibo}`;
    case "anulacion": return f.que === "asiento" ? `Anuló ${asientoNumero(f)}` : `Anuló ${COSA[f.que!]} ${f.recibo}`;
    case "asiento": return f.que === "contabilizacion" ? `Contabilizó ${f.anulacion ? "la anulación del recibo" : "el recibo"} ${f.recibo}`
      : `Registró ${asientoNumero(f)} (${ASIENTO[f.que!] ?? f.que})`;
    case "impresion": return `Imprimió ${f.copia ? "una copia " : ""}${f.que === "hoja" ? (f.copia ? "de la hoja de ruta" : "la hoja de ruta") : (f.copia ? "del recibo" : "el recibo")} ${f.recibo}`;
    default: return `${f.accion} · ${f.objeto}${f.registro ? `: ${f.registro}` : ""}`;
  }
}

// La marca escrita: una anulación o una eliminación no se distinguen solo por el color.
export const marca = (f: Fila) => (f.tipo === "anulacion" ? "Anulación" : f.anulado ? "Anulado después" : f.accion === "Eliminó" ? "Eliminación" : null);

export const importe = (bs: number, moneda?: string | null) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(bs))}`;

export function enlace(f: Fila): { ruta: string; texto: string } | null {
  if (f.asiento_id) return { ruta: rutaAsiento(f.asiento_id), texto: "Ver asiento" };
  if (f.vehiculo_id) return { ruta: `/socios/vehiculo/${f.vehiculo_id}`, texto: "Ver vehículo" };
  if (f.persona_id) return { ruta: `/socios/persona/${f.persona_id}`, texto: "Ver ficha" };
  return null;
}

// En el archivo, que se guarda y se reenvía, no salen datos personales completos: el carnet va enmascarado y el resto no va.
// Los nombres de campo son los de app.bitacora_campo (la prueba 246 los comprueba).
export function cambioParaArchivo(c: Cambio): Cambio {
  const tapar = ["Documento", "C.I."].includes(c.campo) ? enmascarar
    : /^(Teléfono|Celular|Direcci[oó]n|Fecha de nacimiento)$/.test(c.campo) ? () => "no se incluye" : null;
  return tapar ? { ...c, antes: c.antes && tapar(c.antes), despues: c.despues && tapar(c.despues) } : c;
}
// Lo buscado queda escrito en el encabezado: con 5 o más dígitos puede ser un carnet o un teléfono y va enmascarado, salvo un número
// de recibo con su año («CI 1234567» se parece a uno sin año).
export const busquedaParaArchivo = (q: string) =>
  (q.replace(/\D/g, "").length >= 5 && !/^[a-z]{2,6}[ -]*2\d{3}-\d{1,12}$/i.test(q) ? enmascarar(q) : q);

// Lo que se lee de un campo: en una modificación, el antes y el después; al crear o eliminar, el valor que tenía.
export function textoCambio(accion: string, c: Cambio): string {
  const v = (x: string | null) => x ?? "vacío";
  if (accion === "Modificó") return `antes ${v(c.antes)}, ahora ${v(c.despues)}`;
  return v(c.despues ?? c.antes);
}
