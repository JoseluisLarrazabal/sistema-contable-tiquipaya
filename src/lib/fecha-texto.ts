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

// Pone las barras mientras se escribe; respeta las que la persona escribe («5/1/2027») y no estorba al borrar.
export function enmascararFecha(crudo: string): string {
  const pegada = isoATexto(crudo.trim());
  if (pegada) return pegada;
  const partes = [""];
  for (const c of crudo) {
    const i = partes.length - 1;
    if (c >= "0" && c <= "9") {
      if (partes[i].length < (i < 2 ? 2 : 4)) partes[i] += c;
      else if (i < 2) partes.push(c);
    } else if ("/-.".includes(c) && i < 2 && partes[i]) partes.push("");
  }
  return partes.join("/");
}

export function problemaFecha(texto: string, min?: string, max?: string): string {
  if (!texto) return "";
  const iso = textoAIso(texto);
  if (!iso) return "Escribe una fecha que exista, como dd/mm/aaaa.";
  if (min && iso < min) return `La fecha no puede ser anterior al ${isoATexto(min)}.`;
  if (max && iso > max) return `La fecha no puede ser posterior al ${isoATexto(max)}.`;
  return "";
}
