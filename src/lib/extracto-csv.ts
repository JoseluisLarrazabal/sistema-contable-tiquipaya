import { CsvInvalido, leerCsv } from "./csv.ts";

// Convierte el extracto del banco (CSV o lo escrito a mano) a las filas que recibe cargar_extracto. Solo cambia la forma (texto → fecha/número);
// qué es válido lo decide la base, que revisa todas las filas y también al aplicar.
export const MAX_BYTES = 400 * 1024; // el cuerpo de una Server Action admite 1 MB por defecto: sobra margen para el resto del formulario
export const MAX_FILAS = 500; // el mismo tope que cargar_extracto
const MAX_CELDA = 200;
const MAX_ERRORES = 200; // los que se muestran
// Con tantos errores de forma se deja de leer: el archivo no está listo y no se manda a la base. Un extracto admite 500 movimientos y
// cada fila da como mucho un error de forma, así que con 400 ya está claro que el archivo no sirve.
const TOPE_ERRORES = 400;

export const COLUMNAS = ["fecha", "descripcion", "numero_operacion", "importe", "saldo"];
const OBLIGATORIAS = ["fecha", "descripcion", "importe"];
// Un texto que empieza así se ejecuta como fórmula si alguien reabre el extracto en Excel. El importe y el saldo sí pueden empezar con «-».
const FORMULA = ["fecha", "descripcion", "numero_operacion"];

export type FilaExtracto = { fecha: string; descripcion: string; numero_operacion: string | null; importe: number; saldo: number | null };
// origen[i] es el número de fila en la hoja (1 = encabezado) de filas[i]: la base numera desde 1 sobre lo que recibe, la persona ve la hoja.
export type Lectura = { filas: FilaExtracto[]; origen: number[]; errores: string[]; avisos: string[]; total: number; parcial: boolean };

export class ArchivoInvalido extends Error {}

// DD/MM/AAAA (lo que escribe Excel en español) o AAAA-MM-DD. Se devuelve siempre AAAA-MM-DD, que es lo que espera la base.
function aFecha(v: string): string | null {
  const s = v.trim();
  const corta = /^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$/.exec(s);
  const larga = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(s);
  const [a, m, d] = corta ? [+corta[3], +corta[2], +corta[1]] : larga ? [+larga[1], +larga[2], +larga[3]] : [];
  if (!a || !m || !d || m < 1 || m > 12 || d < 1 || d > 31) return null;
  const f = new Date(Date.UTC(a, m - 1, d));
  if (f.getUTCFullYear() !== a || f.getUTCMonth() !== m - 1 || f.getUTCDate() !== d) return null; // 31 de febrero y demás
  return `${String(a).padStart(4, "0")}-${String(m).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
}

// Número como lo escribe el banco: admite «1500.25», «1.500,25» y «1,500.25». Con los dos símbolos, el último es el decimal;
// con uno solo es el decimal, salvo que separe grupos de tres cifras («1,500», «1.500.000»): son miles, porque nadie escribe tres decimales.
function aNumero(v: string): number | null {
  let s = v.replace(/[\s\u00A0]/g, "");
  if (s === "") return null;
  if (/^-?[1-9]\d{0,2}(\.\d{3})+(,\d+)?$/.test(s)) s = s.replace(/\./g, "").replace(",", ".");
  else if (/^-?[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(s)) s = s.replace(/,/g, "");
  else s = s.replace(",", ".");
  if (!/^-?\d+(\.\d+)?$/.test(s)) return null;
  const n = Number(s);
  return Number.isFinite(n) ? n : null;
}

// Huella de 32 hex sobre el texto tal cual se mandó: sirve para que cargar dos veces el mismo archivo no repita nada. No es criptografía,
// solo para reconocer lo mismo. Es la misma para el archivo y para lo escrito a mano si el contenido coincide.
export function huellaDe(texto: string): string {
  // FNV-1a de 32 bits con cuatro semillas distintas (128 bits en total); sin Math.imul el entero se desborda y deja de ser estable.
  const semillas = [0x811c9dc5, 0x01000193, 0x9e3779b9, 0x85ebca6b];
  return semillas.map((sem) => {
    let h = sem >>> 0;
    for (let i = 0; i < texto.length; i++) {
      h ^= texto.charCodeAt(i);
      h = Math.imul(h, 0x01000193) >>> 0;
    }
    return h.toString(16).padStart(8, "0");
  }).join("");
}

// El saldo de cada fila sale del de la anterior más su importe (o al revés, si el banco lista primero lo último). Si no sale, algún importe
// se leyó mal o falta un movimiento: se avisa sin impedir la carga, porque hay bancos que no ordenan los del mismo día.
function saldosRotos(filas: FilaExtracto[], origen: number[], nombre: string): string[] {
  const c = (n: number) => Math.round(n * 100);
  const rotas = (delAnterior: (a: FilaExtracto, f: FilaExtracto) => number) => filas.flatMap((f, i) => {
    const a = filas[i - 1];
    return !a || a.saldo === null || f.saldo === null || c(f.saldo) === c(a.saldo) + delAnterior(a, f) ? [] : [origen[i]];
  });
  const sube = rotas((_, f) => c(f.importe)), baja = rotas((a) => -c(a.importe));
  const r = sube.length <= baja.length ? sube : baja;
  return r.length ? [`${nombre} ${r[0]}: el saldo no sale del anterior con ese importe${r.length > 1 ? ` (pasa en ${r.length})` : ""}. Revisa que los importes se hayan leído bien y que no falte un movimiento.`] : [];
}

// Convierte lo escrito a mano al mismo CSV que leerExtracto vuelve a leer: así el archivo y los movimientos escritos a mano pasan por el
// mismo camino, con los mismos errores y la misma huella. Los separadores y comillas se escapan como hace el lector.
export function aCsvCrudo(celdas: string[][]): string {
  const celda = (v: string) => (/[;"\r\n]/.test(v) ? `"${v.replace(/"/g, '""')}"` : v);
  return [COLUMNAS.join(";"), ...celdas.map((f) => f.map(celda).join(";"))].join("\r\n") + "\r\n";
}

export function aCsv(filas: FilaExtracto[]): string {
  return aCsvCrudo(filas.map((f) => [f.fecha, f.descripcion, f.numero_operacion ?? "", String(f.importe), f.saldo === null ? "" : String(f.saldo)]));
}

// Con `aMano` los números son los del renglón en pantalla: el encabezado lo pone aCsvCrudo y la persona no lo ve.
export function leerExtracto(texto: string, aMano = false): Lectura {
  let reg: string[][];
  let base = aMano ? -1 : 0;
  const nombre = aMano ? "Renglón" : "Fila";
  try {
    // Excel con la línea «sep=;» arriba (la pone para abrir en columnas): no es parte del extracto.
    const sinSep = texto.replace(/^\uFEFF?sep=.[ \t]*(\r\n|\n|\r)/i, "");
    if (sinSep !== texto) base = 1; // la hoja de Excel mostraría esa línea como fila 1
    reg = leerCsv(sinSep);
  } catch (e) {
    if (e instanceof CsvInvalido) throw new ArchivoInvalido(`Fila ${e.fila + base}: ${e.message}. Revisa las comillas de esa fila.`);
    throw e;
  }
  if (reg.length === 0) throw new ArchivoInvalido("El archivo está vacío.");
  const cab = reg[0].map((c) => c.trim().toLowerCase());
  // Columnas vacías al final (Excel las arrastra: «;;;;»): se ignoran en el encabezado y en las filas, mientras estén vacías.
  while (cab.length && cab[cab.length - 1] === "") cab.pop();
  const errores: string[] = [];
  let total = 0;
  const mal = (fila: number, m: string) => { total++; if (errores.length < MAX_ERRORES) errores.push(`${nombre} ${fila}: ${m}`); };
  cab.forEach((c, i) => {
    if (!COLUMNAS.includes(c)) mal(1 + base, `columna desconocida «${c.slice(0, 40)}». Usa las columnas de la plantilla.`);
    else if (cab.indexOf(c) !== i) mal(1 + base, `la columna «${c}» está repetida.`);
  });
  for (const c of OBLIGATORIAS) if (!cab.includes(c)) mal(1 + base, `falta la columna «${c}».`);
  if (total) return { filas: [], origen: [], errores, avisos: [], total, parcial: false };

  const conDatos = reg.slice(1).filter((c) => c.some((x) => x.trim() !== "")).length;
  if (conDatos > MAX_FILAS) throw new ArchivoInvalido(`El archivo tiene ${conDatos} movimientos y un extracto admite hasta ${MAX_FILAS} por carga.`);

  const filas: FilaExtracto[] = [], origen: number[] = [];
  for (let k = 1; k < reg.length && total < TOPE_ERRORES; k++) {
    const celdas = reg[k].slice();
    const n = k + 1 + base;
    if (celdas.every((c) => c.trim() === "")) continue; // fila en blanco (Excel arrastra `;;;;`)
    // Las columnas vacías del final se quitan solo si el encabezado también las trae: en un archivo con comas, «1500,25,» sin comillas
    // son un importe partido en dos celdas y no una columna vacía.
    while (celdas.length > cab.length && celdas.length <= reg[0].length && celdas[celdas.length - 1].trim() === "") celdas.pop();
    if (celdas.length !== cab.length) { mal(n, `tiene ${celdas.length} columnas y el encabezado ${cab.length}. Puede haber un separador o unas comillas de más.`); continue; }
    const vals: Record<string, string> = {};
    let bien = true;
    cab.forEach((col, i) => {
      const v = celdas[i].trim();
      if (v === "") return;
      if (v.length > MAX_CELDA) { bien = false; return mal(n, `${col}: demasiado largo (máximo ${MAX_CELDA} caracteres).`); }
      if (/[\u0000-\u001f\u007f]/.test(v)) { bien = false; return mal(n, `${col}: contiene saltos de línea u otros caracteres no válidos.`); }
      if (FORMULA.includes(col) && /^[=+\-@]/.test(v)) { bien = false; return mal(n, `${col}: no puede empezar con = + - @ (Excel lo tomaría como fórmula). Quita ese símbolo.`); }
      vals[col] = v;
    });
    if (!bien) continue;

    const fecha = aFecha(vals.fecha ?? "");
    if (!fecha) { mal(n, "fecha: escribe DD/MM/AAAA (o AAAA-MM-DD)."); continue; }
    const importe = aNumero(vals.importe ?? "");
    if (importe === null) { mal(n, "importe: debe ser un número, con punto o coma decimal. No hace falta el signo de moneda."); continue; }
    if (importe === 0) { mal(n, "importe: no puede ser cero: un movimiento entra o sale."); continue; }
    let saldo: number | null = null;
    if (vals.saldo !== undefined && vals.saldo !== "") {
      saldo = aNumero(vals.saldo);
      if (saldo === null) { mal(n, "saldo: debe ser un número, con punto o coma decimal."); continue; }
    }
    const numero = vals.numero_operacion ?? "";
    if (/^\d([.,]\d+)?E\+?\d+$/i.test(numero)) { mal(n, `numero_operacion: Excel lo cambió a «${numero}» y se perdió el número. Pon la columna como Texto y vuelve a copiarlo.`); continue; }
    if (vals.descripcion === undefined || vals.descripcion === "") { mal(n, "descripcion: es obligatoria."); continue; }
    filas.push({ fecha, descripcion: vals.descripcion, numero_operacion: numero === "" ? null : numero, importe, saldo });
    origen.push(n);
  }
  if (!total && filas.length === 0) mal(1 + base, "no hay ningún movimiento debajo del encabezado.");
  return { filas, origen, errores, avisos: saldosRotos(filas, origen, nombre), total, parcial: total >= TOPE_ERRORES };
}

// Plantilla con movimientos ficticios (sin tildes: con «sep=;» Excel puede ignorar el BOM y mostrarlas mal), con punto y coma y BOM para que Excel en español la abra en columnas. Usa punto decimal y sin
// separador de miles, que es lo que menos discusiones trae entre bancos.
const PLANTILLA_FILAS = [
  "sep=;", // Excel la usa para abrir en columnas sea cual sea su configuración regional; leerExtracto la ignora
  COLUMNAS.join(";"),
  "01/06/2027;Abono de socio OP-1;OP-1;1500.00;1500.00",
  "05/06/2027;Pago de servicio de luz;OP-2;-300.00;1200.00",
  "10/06/2027;Abono de socio OP-3;OP-3;900.00;2100.00",
];
export const PLANTILLA = "\uFEFF" + PLANTILLA_FILAS.join("\r\n") + "\r\n";
