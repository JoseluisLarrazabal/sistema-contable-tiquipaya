// Lector de CSV como lo exporta Excel en español: coma o punto y coma, comillas con "" escapadas, saltos dentro de comillas, BOM y fin de línea de Windows.
// shortcut: no entiende .xlsx ni otras codificaciones que UTF-8; cuando la contadora pida .xlsx directo, usar una librería.
export class CsvInvalido extends Error {
  fila: number; // registro (1 = encabezado) donde empieza el problema
  constructor(message: string, fila: number) { super(message); this.fila = fila; }
}

// Separador: el que más aparezca fuera de comillas en el primer registro (el encabezado). Empate o ninguno: coma.
function separador(t: string): string {
  let comillas = false, comas = 0, puntos = 0;
  for (const c of t) {
    if (c === '"') comillas = !comillas;
    else if (!comillas && (c === "\n" || c === "\r")) break;
    else if (!comillas && c === ",") comas++;
    else if (!comillas && c === ";") puntos++;
  }
  return puntos > comas ? ";" : ",";
}

// Devuelve un arreglo de registros (celdas sin recortar). Un registro vacío (línea en blanco) llega como [""]: el llamador decide si lo ignora.
export function leerCsv(texto: string): string[][] {
  const t = texto.startsWith("\uFEFF") ? texto.slice(1) : texto;
  const sep = separador(t);
  const filas: string[][] = [];
  let fila: string[] = [], celda = "", comillas = false, iniciada = false, inicioComillas = 1;
  const n = t.length;
  for (let i = 0; i < n; i++) {
    const c = t[i];
    if (comillas) {
      if (c !== '"') celda += c;
      else if (t[i + 1] === '"') { celda += '"'; i++; }
      else {
        comillas = false;
        const s = t[i + 1];
        if (s !== undefined && s !== sep && s !== "\n" && s !== "\r") throw new CsvInvalido("hay texto después de cerrar unas comillas", filas.length + 1);
      }
    } else if (c === '"' && celda === "" && !iniciada) { comillas = true; iniciada = true; inicioComillas = filas.length + 1; }
    else if (c === sep) { fila.push(celda); celda = ""; iniciada = false; }
    else if (c === "\n" || c === "\r") {
      if (c === "\r" && t[i + 1] === "\n") i++;
      fila.push(celda); filas.push(fila); fila = []; celda = ""; iniciada = false;
    } else celda += c;
  }
  if (comillas) throw new CsvInvalido("unas comillas nunca se cierran", inicioComillas);
  if (celda !== "" || fila.length || iniciada) { fila.push(celda); filas.push(fila); }
  return filas;
}
