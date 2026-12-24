import { CsvInvalido, leerCsv } from "./csv.ts";

// Convierte el CSV de saldos a las filas de revisar_apertura y registrar_apertura. Solo cambia la forma (columnas, importes y fechas como los
// escribe Excel); las reglas de cada fila las decide la base, con el número de fila de la hoja.
export const MAX_BYTES = 200 * 1024;
export const MAX_FILAS = 200; // el mismo tope que app.apertura_validar
const MAX_CELDA = 200;

export const COLUMNAS = ["tipo", "codigo", "persona", "debe", "haber", "dolares", "vencimiento", "detalle"] as const;
export type FilaApertura = { fila: number } & Partial<Record<(typeof COLUMNAS)[number], string>>;
export type LecturaApertura = { filas: FilaApertura[]; errores: string[] };

const IMPORTES: readonly string[] = ["debe", "haber", "dolares"];
const PUNTO_DECIMAL = /^(\d+|\d{1,3}(,\d{3})+)\.\d{1,2}$/; // «1234.5», «1,234.50»
// Con un solo punto y tres cifras no se sabe si es de miles o decimal. Lo que empieza en «0.» no es de miles.
export const ambiguo = (v: string) => /^[1-9]\d{0,2}\.\d{3}$/.test(v);

// «1.234,50», «1,234.50», «1234,5» y «1234.50» → «1234.50». Lo demás pasa como está y la base dice qué fila está mal.
export function importeDeHoja(v: string): string {
  if (/^[1-9]\d{0,2}(\.\d{3})+(,\d{1,2})?$/.test(v)) return v.replaceAll(".", "").replace(",", ".");
  if (/^\d{1,3}(,\d{3})+\.\d{1,2}$/.test(v)) return v.replaceAll(",", "");
  return /^\d+,\d{1,2}$/.test(v) ? v.replace(",", ".") : v;
}

// «31/12/2026» → «2026-12-31».
export function fechaDeHoja(v: string): string {
  const m = /^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/.exec(v);
  if (!m) return v;
  const iso = `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  const d = new Date(iso);
  return !Number.isNaN(d.getTime()) && d.toISOString().startsWith(iso) ? iso : v; // una fecha imposible la nombra la base como se escribió
}

export function leerApertura(texto: string): LecturaApertura {
  const mal = (...errores: string[]) => ({ filas: [], errores });
  if (texto.includes("\uFFFD")) return mal("El archivo no está en UTF-8: en Excel usa Guardar como → CSV UTF-8.");
  // La línea «sep=;» que Excel usa para abrir en columnas no es parte de los saldos, pero la hoja la muestra como fila 1.
  const sinSep = texto.replace(/^\uFEFF?sep=.[ \t]*(\r\n|\n|\r)/i, "");
  const base = sinSep === texto ? 0 : 1;
  let reg: string[][];
  try {
    reg = leerCsv(sinSep);
  } catch (e) {
    if (e instanceof CsvInvalido) return mal(`Fila ${e.fila + base}: ${e.message}. Revisa las comillas de esa fila.`);
    throw e;
  }
  const cab = (reg[0] ?? []).map((c) => c.trim().toLowerCase());
  while (cab.length && cab[cab.length - 1] === "") cab.pop();
  const columnas = cab.filter((c): c is (typeof COLUMNAS)[number] => (COLUMNAS as readonly string[]).includes(c));
  if (!cab.includes("tipo") || columnas.length !== cab.length || new Set(cab).size !== cab.length) {
    return mal(`Fila ${1 + base}: el encabezado no es el de la plantilla. Las columnas son ${COLUMNAS.join(", ")}.`);
  }

  const filas: FilaApertura[] = [], errores: string[] = [];
  // El formato de los importes es del archivo entero: si usa punto decimal, «123.456» deja de leerse como miles.
  const conPunto = reg.slice(1).some((r) => r.some((c, i) => IMPORTES.includes(cab[i]) && PUNTO_DECIMAL.test(c.trim())));
  for (let k = 1; k < reg.length; k++) {
    const celdas = reg[k].map((c) => c.trim());
    if (celdas.every((c) => c === "")) continue; // Excel arrastra filas vacías
    const n = k + 1 + base;
    while (celdas.length > cab.length && celdas[celdas.length - 1] === "") celdas.pop();
    if (celdas.length > cab.length) { errores.push(`Fila ${n}: tiene más columnas que el encabezado. Puede haber un separador de más.`); continue; }
    const fila: FilaApertura = { fila: n };
    columnas.forEach((col, i) => {
      const v = celdas[i] ?? "";
      if (v === "") return;
      if (v.length > MAX_CELDA) errores.push(`Fila ${n}: ${col} es demasiado largo (máximo ${MAX_CELDA} caracteres).`);
      // Un texto que empieza así se ejecuta como fórmula si se reabre exportado en Excel.
      else if (col === "detalle" && /^[=+\-@]/.test(v)) errores.push(`Fila ${n}: el detalle no puede empezar con = + - @. Quita ese símbolo.`);
      else if (IMPORTES.includes(col) && conPunto && ambiguo(v)) errores.push(`Fila ${n}: ${col} «${v}» es ambiguo porque el archivo usa punto decimal. Escríbelo sin separador de miles.`);
      else fila[col] = IMPORTES.includes(col) ? importeDeHoja(v) : col === "vencimiento" ? fechaDeHoja(v) : v;
    });
    filas.push(fila);
  }
  if (filas.length > MAX_FILAS) return mal(`El archivo tiene ${filas.length} filas y una carga admite hasta ${MAX_FILAS}. Divídelo en partes.`);
  if (!filas.length && !errores.length) return mal("El archivo no tiene ninguna fila debajo del encabezado.");
  return { filas, errores };
}

// Una fila de ejemplo de cada tipo, sin importes: si se sube sin llenarla, se rechaza y no registra nada.
export const PLANTILLA = "\uFEFF" + [
  "sep=;",
  COLUMNAS.join(";"),
  "cuenta;NUMERO-DE-CUENTA;;;;;;",
  "caja;CODIGO-DE-CAJA-O-BANCO;;;;;;",
  "ahorro;;CODIGO-DEL-SOCIO;;;;;",
  "deuda;CUENTA-DE-DEUDAS;CODIGO-DE-PERSONA;;;;;",
].join("\r\n") + "\r\n";
