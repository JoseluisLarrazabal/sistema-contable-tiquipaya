import { fechaReal } from "./fechas.ts";

// El campo se escribe dd/mm/aaaa; hacia la base y los formularios viaja siempre AAAA-MM-DD.
export function isoATexto(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso);
  return m ? `${m[3]}/${m[2]}/${m[1]}` : "";
}

export function textoAIso(texto: string): string {
  const m = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(texto);
  if (!m) return "";
  const iso = `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  return fechaReal(iso) ? iso : "";
}

const LARGO = [2, 2, 4];

// Pone las barras mientras se escribe; respeta las que la persona escribe («5/1/2027») y no mueve las cifras de sitio al borrar.
export function enmascararFecha(crudo: string): string {
  const pegada = isoATexto(crudo.trim());
  if (pegada) return pegada;
  const tramos = crudo.split(/[/.-]/).map((t) => t.replace(/\D/g, ""));
  // Un tramo vacío con algo detrás se queda (se corrige el día o el mes); dos vacíos al final son una barra repetida.
  while (tramos.length > 1 && !tramos.at(-1) && !tramos.at(-2)) tramos.pop();
  // Donde falta la barra, lo que sobra de un tramo pasa al siguiente.
  for (let i = 0; i < 2 && tramos.length < 3; i++) {
    if (tramos[i]?.length > 2) tramos.splice(i, 1, tramos[i].slice(0, 2), tramos[i].slice(2));
  }
  return tramos.slice(0, 3).map((t, i) => t.slice(0, LARGO[i])).join("/");
}

// Cuando la máscara cambia lo escrito a media fecha, el cursor queda donde acaba lo que tenía delante, ya enmascarado.
export function cursorTras(crudo: string, nuevo: string, cursor: number): number {
  const delante = enmascararFecha(crudo.slice(0, cursor));
  let p = 0;
  while (p < delante.length && delante[p] === nuevo[p]) p++;
  return p;
}

export function problemaFecha(texto: string, min?: string, max?: string): string {
  if (!texto) return "";
  const iso = textoAIso(texto);
  if (!iso) return "Escribe una fecha que exista, como dd/mm/aaaa.";
  if (min && iso < min) return `La fecha no puede ser anterior al ${isoATexto(min)}.`;
  if (max && iso > max) return `La fecha no puede ser posterior al ${isoATexto(max)}.`;
  return "";
}
