import { Invalida, texto } from "./socios-entrada.ts";
import { codigo } from "./configuracion-entrada.ts";
import { parsearMonto } from "./dinero.ts";
import { fechaReal, hoyIso } from "./fechas.ts";

// Entrada de los formularios de activos fijos, validada en el servidor. La base sigue siendo quien decide las reglas de negocio.
export { Invalida, texto };

export const ESTADOS: Record<"en_uso" | "en_reparacion" | "baja", string> = { en_uso: "En uso", en_reparacion: "En reparación", baja: "Dado de baja" };

const crudo = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === "string" ? v.trim() : "";
};

export const marcado = (f: FormData, k: string) => f.get(k) === "si";

// Categoría del activo: el código que se eligió en Configuración.
export function categoria(f: FormData, k: string): string {
  return codigo(f, k, "Categoría");
}

// Costo de compra en Bs, hasta dos decimales. «etiqueta» sirve para los otros importes (mejora, deterioro).
export function costo(f: FormData, k: string, etiqueta = "Costo"): number {
  const cent = parsearMonto(crudo(f, k));
  if (cent === null || cent <= 0) throw new Invalida(`${etiqueta}: escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 12000, 12000,50 o 1.234,00).`, k);
  return cent / 100;
}

// Lo depreciado antes de usar el sistema: opcional, y con el mes hasta el que llega.
export function depInicial(f: FormData): { dep_inicial: number | null; dep_inicial_hasta: string | null } {
  const v = crudo(f, "dep_inicial"), hasta = crudo(f, "dep_inicial_hasta");
  const cent = v ? parsearMonto(v) : 0;
  if (cent === null || cent < 0) throw new Invalida("Ya depreciado: escribe un importe con hasta 2 decimales (por ejemplo 1234 o 1.234,00), o déjalo vacío.", "dep_inicial");
  if (hasta && !fechaReal(hasta)) throw new Invalida("Depreciado hasta: escribe una fecha válida.", "dep_inicial_hasta");
  if (cent > 0 && !hasta) throw new Invalida("Depreciado hasta: indica el último mes ya depreciado.", "dep_inicial_hasta");
  return { dep_inicial: cent > 0 ? cent / 100 : null, dep_inicial_hasta: hasta || null };
}

// Disponibilidad, residual y vida propia son opcionales: vacíos son la fecha de compra, cero y la vida de la categoría.
export function datosCalculo(f: FormData, compra: string, total: number) {
  const uso = crudo(f, "en_uso_desde"), r = crudo(f, "valor_residual");
  // Puede ser futura: un bien comprado que todavía no se usa.
  if (uso && (!fechaReal(uso) || uso < compra)) throw new Invalida("Disponible desde: no puede ser anterior a la fecha de compra.", "en_uso_desde");
  const cent = r ? parsearMonto(r) : 0;
  if (cent === null || cent < 0 || cent > Math.round(total * 100)) throw new Invalida("Valor residual: un importe entre 0 y el costo, con hasta 2 decimales (por ejemplo 1234 o 1.234,00), o vacío.", "valor_residual");
  return { en_uso_desde: uso || null, valor_residual: cent / 100, vida_util_anios: vidaUtil(f, "vida_util_anios"), motivo: texto(f, "motivo", "Motivo del cambio", 200, false) };
}

// La fecha de compra es obligatoria y no puede ser futura: un activo que aún no se compró no es un activo.
export function fechaCompra(f: FormData, k: string, hoy = hoyIso()): string {
  const v = crudo(f, k);
  if (!v) throw new Invalida("Fecha de compra: es obligatoria.", k);
  if (!fechaReal(v)) throw new Invalida("Fecha de compra: escribe una fecha válida.", k);
  if (v > hoy) throw new Invalida("Fecha de compra: no puede ser futura.", k);
  return v;
}

// El número del asiento de la compra es opcional. Se comprueba contra los asientos que existen: aquí solo se valida la forma.
export function asientoNumero(f: FormData, k: string): string | null {
  const v = crudo(f, k);
  if (!v) return null;
  if (!/^\d{1,12}$/.test(v)) throw new Invalida("Número de asiento: solo cifras, sin puntos ni guiones.", k);
  return v;
}

// Solo hace falta si el número se repite entre años (la numeración empieza de nuevo cada gestión): lo pide la base.
export function asientoAnio(f: FormData, k: string): string | null {
  const v = crudo(f, k);
  if (!v) return null;
  if (!/^\d{4}$/.test(v)) throw new Invalida("Año del asiento: cuatro cifras, como 2027.", k);
  return v;
}

// Llegar a «dado de baja» se hace aparte, con su motivo.
export function estado(f: FormData, k: string): string | null {
  const v = crudo(f, k);
  if (!v) return null; // alta: queda en uso
  if (v !== "en_uso" && v !== "en_reparacion") throw new Invalida("Estado: elige en uso o en reparación.", k);
  return v;
}

// La vida útil en años se escribe en Configuración: la confirma la contadora, no el código.
export function vidaUtil(f: FormData, k: string): number | null {
  const v = crudo(f, k);
  if (!v) return null;
  if (!/^\d{1,3}$/.test(v)) throw new Invalida("Vida útil: solo cifras, de 1 a 100.", k);
  const n = Number(v);
  if (n < 1 || n > 100) throw new Invalida("Vida útil: debe estar entre 1 y 100 años.", k);
  return n;
}

// Una categoría que se deprecia puede quedar sin vida útil (falta completar); una que no se deprecia va sin ella.
export function depreciaYVida(f: FormData): { deprecia: boolean; vida: number | null } {
  const deprecia = marcado(f, "deprecia");
  const vida = vidaUtil(f, "vida_util_anios");
  if (!deprecia && vida !== null) throw new Invalida("Vida útil: una categoría que no se deprecia va sin vida útil.", "vida_util_anios");
  return { deprecia, vida };
}
