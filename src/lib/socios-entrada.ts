import { fechaReal, hoyIso } from "./fechas.ts";

// Entrada de los formularios de /socios, validada en el servidor. La BD sigue siendo quien decide las reglas de negocio.
// `campo`: el name del campo del formulario que causó el error; la pantalla lo muestra junto a ese campo.
export class Invalida extends Error {
  readonly campo?: string;
  constructor(mensaje: string, campo?: string) {
    super(mensaje);
    this.campo = campo;
  }
}

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const MODALIDADES = ["hoja_ruta", "camioneta", "radio_movil", "volqueta"] as const;
export const ETIQUETA_MODALIDAD: Record<string, string> = { hoja_ruta: "Hoja de ruta", camioneta: "Camioneta", radio_movil: "Radio móvil", volqueta: "Volqueta" };
// Fuera de la hoja de ruta la categoría no se pregunta: la da la modalidad (código en Configuración, Categorías).
export const CATEGORIA_DE_MODALIDAD: Record<string, string> = { camioneta: "CAMIONETAS", radio_movil: "RADIOMOVIL", volqueta: "VOLQUETAS" };

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

export function uuid(f: FormData, k: string, falta = "Falta un dato: recarga la página e intenta de nuevo.", campo?: string): string {
  const v = crudo(f, k);
  if (!UUID.test(v)) throw new Invalida(falta, campo);
  return v;
}

export function uuidOpcional(f: FormData, k: string): string | null {
  return crudo(f, k) === "" ? null : uuid(f, k);
}

export function texto(f: FormData, k: string, etiqueta: string, max: number, obligatorio = false): string | null {
  const v = crudo(f, k);
  if (!v) {
    if (obligatorio) throw new Invalida(`${etiqueta}: es obligatorio.`);
    return null;
  }
  if (v.length > max) throw new Invalida(`${etiqueta}: máximo ${max} caracteres.`);
  if (/[\u0000-\u001f\u007f]/.test(v)) throw new Invalida(`${etiqueta}: contiene caracteres no válidos.`);
  return v;
}

// Vacío = hoy (lo resuelve la BD con la zona de la org). Nunca futura.
export function fecha(f: FormData, k: string, hoy = hoyIso()): string | null {
  const v = crudo(f, k);
  if (!v) return null;
  if (!fechaReal(v)) throw new Invalida("La fecha no es válida.");
  if (v > hoy) throw new Invalida("La fecha no puede ser futura.");
  return v;
}

// El derecho al trabajo rige desde la semana en curso (nunca hacia atrás) o más adelante, hasta dos meses (la base lo exige igual).
export function minDesdeDerecho(hoy = hoyIso()) {
  const d = new Date(`${hoy}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7));
  return d.toISOString().slice(0, 10);
}
export const maxDesdeDerecho = () => hoyIso(new Date(Date.now() + 60 * 86_400_000));

export function placa(f: FormData, k: string): string {
  const v = texto(f, k, "Placa", 12, true)!;
  if (!/^[A-Za-z0-9][A-Za-z0-9 -]*$/.test(v) || v.replace(/[^A-Za-z0-9]/g, "").length < 3) throw new Invalida("Placa: usa letras y números (mínimo 3).");
  return v;
}

// Las placas del padrón son 3 o 4 números y 3 letras, en cualquier orden. Otra forma no se rechaza: se pregunta.
export const placaRara = (v: string) => !/^(?=(?:\D*\d){3,4}\D*$)(?=(?:\d*[A-Z]){3}\d*$)[A-Z0-9]+$/.test(v.replace(/[\s-]/g, "").toUpperCase());

// Números o símbolos en el nombre de una persona natural. Hay algunos reales: se pregunta.
export const nombreRaro = (v: string) => /[^\p{L}\p{M}\s.'’-]/u.test(v);

export function modalidad(f: FormData, k: string): (typeof MODALIDADES)[number] {
  const v = crudo(f, k);
  if (!(MODALIDADES as readonly string[]).includes(v)) throw new Invalida("Elige la modalidad.");
  return v as (typeof MODALIDADES)[number];
}

export function tipoPersona(f: FormData, k: string): "natural" | "juridica" {
  const v = crudo(f, k);
  if (v !== "natural" && v !== "juridica") throw new Invalida("Elige el tipo de persona.");
  return v;
}

// ID-05: «00», números sin ceros delante (777, 0777 y «Móvil 777» no son tres móviles) y los que empiezan con S («S-11» y «s 11» son S11).
// La base lo exige y normaliza igual (app.nro_movil).
export function numeroMovil(f: FormData): string | null {
  const n = texto(f, "nro_movil", "N.º de radiomóvil", 20)?.toUpperCase().replace(/^S[\s-]*/, "S") ?? null;
  if (n !== null && !/^(00|S?[1-9]\d{0,5})$/.test(n)) throw new Invalida("Escribe el número de móvil en números y sin ceros delante; también 00, o S y el número (S11).", "nro_movil");
  return n;
}

// Entero entre min y max; `campo` marca dónde pintar el error.
export function entero(f: FormData, k: string, etiqueta: string, min: number, max: number): number {
  const v = crudo(f, k);
  if (!/^\d{1,6}$/.test(v) || Number(v) < min || Number(v) > max) throw new Invalida(`${etiqueta}: un número entero de ${min} a ${max}.`, k);
  return Number(v);
}
