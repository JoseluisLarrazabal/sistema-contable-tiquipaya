import { CsvInvalido, leerCsv } from "./csv.ts";

// Convierte el CSV de la contadora a las filas que recibe importar_plan_cuentas. Solo cambia la forma (texto → booleano/número); las reglas del plan
// (códigos, padres, clases) las decide la base, que revisa todas las filas y también al aplicar.
export const MAX_BYTES = 400 * 1024; // el cuerpo de una Server Action admite 1 MB por defecto: sobra margen para el resto del formulario
export const MAX_FILAS = 2000; // el mismo tope que importar_plan_cuentas
const MAX_CELDA = 200;
const MAX_ERRORES = 200;

export const COLUMNAS = ["codigo", "nombre", "naturaleza", "clase", "imputable", "requiere_auxiliar", "moneda", "rubro_eeff", "padre", "nivel", "activa"];
const OBLIGATORIAS = ["codigo", "nombre", "naturaleza", "clase", "imputable"];
const BOOLEANAS = ["imputable", "requiere_auxiliar", "activa"];
const SI = ["true", "verdadero", "si", "sí", "1"], NO = ["false", "falso", "no", "0"]; // Excel en español escribe VERDADERO/FALSO

export type FilaPlan = Record<string, string | boolean | number>;
export type Lectura = { filas: FilaPlan[]; origen: number[]; errores: string[] };

export class ArchivoInvalido extends Error {}

// origen[i] es el número de fila en la hoja (1 = encabezado) de filas[i]: la base numera desde 1 sobre lo que recibe, la persona ve la hoja.
export function leerPlan(texto: string): Lectura {
  let reg: string[][];
  try {
    reg = leerCsv(texto);
  } catch (e) {
    if (e instanceof CsvInvalido) throw new ArchivoInvalido(`Fila ${e.fila}: ${e.message}. Revisa las comillas de esa fila.`);
    throw e;
  }
  if (reg.length === 0) throw new ArchivoInvalido("El archivo está vacío.");
  const cab = reg[0].map((c) => c.trim().toLowerCase());
  const errores: string[] = [];
  const mal = (fila: number, m: string) => { if (errores.length < MAX_ERRORES) errores.push(`Fila ${fila}: ${m}`); };
  cab.forEach((c, i) => {
    if (!COLUMNAS.includes(c)) mal(1, `columna desconocida «${c.slice(0, 40)}». Usa las columnas de la plantilla.`);
    else if (cab.indexOf(c) !== i) mal(1, `la columna «${c}» está repetida.`);
  });
  for (const c of OBLIGATORIAS) if (!cab.includes(c)) mal(1, `falta la columna «${c}».`);
  if (errores.length) return { filas: [], origen: [], errores };
  if (reg.length - 1 > MAX_FILAS) throw new ArchivoInvalido(`El archivo tiene más de ${MAX_FILAS} filas: divídelo.`);

  const filas: FilaPlan[] = [], origen: number[] = [];
  reg.slice(1).forEach((celdas, k) => {
    const n = k + 2;
    if (celdas.every((c) => c.trim() === "")) return; // fila en blanco (Excel arrastra `;;;;`)
    if (celdas.length !== cab.length) return mal(n, `tiene ${celdas.length} columnas y el encabezado ${cab.length}. Puede haber un separador o unas comillas de más.`);
    const fila: FilaPlan = {};
    let bien = true;
    cab.forEach((col, i) => {
      const v = celdas[i].trim();
      if (v === "") return;
      if (v.length > MAX_CELDA) { bien = false; return mal(n, `${col}: demasiado largo (máximo ${MAX_CELDA} caracteres).`); }
      if (/[\u0000-\u001f\u007f]/.test(v)) { bien = false; return mal(n, `${col}: contiene saltos de línea u otros caracteres no válidos.`); }
      if (BOOLEANAS.includes(col)) {
        const b = v.toLowerCase();
        if (SI.includes(b)) fila[col] = true;
        else if (NO.includes(b)) fila[col] = false;
        else { bien = false; mal(n, `${col}: escribe true o false (también VERDADERO/FALSO).`); }
      } else if (col === "nivel") {
        if (/^\d{1,2}$/.test(v)) fila[col] = Number(v);
        else { bien = false; mal(n, "nivel: debe ser un número entero."); }
      } else if (col === "nombre" || col === "rubro_eeff") {
        // Un texto que empieza así se ejecuta como fórmula si alguien reabre el plan exportado en Excel.
        if (/^[=+\-@]/.test(v)) { bien = false; mal(n, `${col}: no puede empezar con = + - @ (Excel lo tomaría como fórmula). Quita ese símbolo.`); }
        else fila[col] = v;
      } else fila[col] = col === "naturaleza" || col === "clase" ? v.toLowerCase() : col === "moneda" ? v.toUpperCase() : v;
    });
    if (bien) { filas.push(fila); origen.push(n); }
  });
  if (!errores.length && filas.length === 0) mal(1, "no hay ninguna cuenta debajo del encabezado.");
  return { filas, origen, errores };
}

// Plantilla con cuentas ficticias: un plan mínimo y completo (cada grupo con su cuenta de movimiento), con punto y coma y BOM para que Excel en español la abra en columnas.
const PLANTILLA_FILAS = [
  COLUMNAS.join(";"),
  "1;ACTIVO;deudora;activo;false;false;BOB;;;1;true",
  "11;Activo corriente;deudora;activo;false;false;BOB;;1;2;true",
  "111;Disponibilidades;deudora;activo;false;false;BOB;;11;3;true",
  "11101;Caja de ejemplo;deudora;activo;false;false;BOB;;111;4;true",
  "1110101;Caja de ejemplo en bolivianos;deudora;activo;true;false;BOB;;11101;5;true",
  "4;INGRESOS;acreedora;ingreso;false;false;BOB;;;1;true",
  "41;Ingresos de ejemplo;acreedora;ingreso;false;false;BOB;;4;2;true",
  "411;Servicios de ejemplo;acreedora;ingreso;false;false;BOB;;41;3;true",
  "41101;Cobros de ejemplo;acreedora;ingreso;true;false;BOB;;411;4;true",
  "5;GASTOS;deudora;gasto;false;false;BOB;;;1;true",
  "51;Gastos de ejemplo;deudora;gasto;false;false;BOB;;5;2;true",
  "511;Servicios básicos de ejemplo;deudora;gasto;false;false;BOB;;51;3;true",
  "51101;Luz de ejemplo;deudora;gasto;true;false;BOB;;511;4;true",
];
export const PLANTILLA = "\uFEFF" + PLANTILLA_FILAS.join("\r\n") + "\r\n";
