import { aCentavos, formatearMonto } from "./dinero.ts";

// Lo que ve la contadora al contar. Los cortes válidos vienen de la base (arqueo_datos): aquí no se repiten.
export const MAX_CANTIDAD = 1_000_000;

export const moneda = (m: string) => (m === "USD" ? "USD" : "Bs");
export const montoMoneda = (centavos: number, m: string) => `${moneda(m)} ${formatearMonto(centavos)}`;

// «26», «26 » -> 26; vacío -> 0; cualquier otra cosa (signo, coma, letras) -> null.
export function parsearCantidad(texto: string): number | null {
  const t = texto.trim();
  if (t === "") return 0;
  if (!/^\d{1,7}$/.test(t)) return null;
  const n = Number(t);
  return n <= MAX_CANTIDAD ? n : null;
}

// Total contado en centavos. Una cantidad inválida cuenta como cero (la pantalla la marca aparte).
export function totalContado(cortes: number[], cantidades: string[]): number {
  return cortes.reduce((s, c, i) => s + aCentavos(c) * (parsearCantidad(cantidades[i] ?? "") ?? 0), 0);
}


// Objeto para registrar_conteo: {"200": 3, "0.5": 2}. Solo cortes con cantidad.
export const SIN_CANTIDADES = "Escribe cuántos billetes y monedas hay en la caja. Si está vacía, escribe 0.";
// Un conteo en cero (también en dólares) se confirma antes de guardarlo.
export const contadoEnCero = (total: number, totalUsd: number) => total === 0 && totalUsd === 0;

export function armarCortes(cortes: number[], cantidades: string[]): Record<string, number> {
  const o: Record<string, number> = {};
  cortes.forEach((c, i) => {
    const t = (cantidades[i] ?? "").trim();
    const n = parsearCantidad(t);
    if (t !== "" && n !== null) o[String(c)] = n; // un 0 escrito viaja: la acción distingue «caja vacía» de «no se contó»
  });
  return o;
}

// «Faltan Bs 20,00», «Sobran Bs 5,00», «La caja cuadra». La diferencia es contado - esperado.
export function textoDiferencia(difCentavos: number, m: string): string {
  if (difCentavos === 0) return "La caja cuadra";
  return `${difCentavos < 0 ? "Faltan" : "Sobran"} ${montoMoneda(Math.abs(difCentavos), m)}`;
}

// Qué decir del ajuste de un conteo: [en negrita, el resto]. Uno anulado no regulariza nada.
export function notaAjuste(a: { motivo: string; preparado_por: string | null; autorizado_por: string | null; recibo: string | null; anulado: boolean | null }): [string, string] {
  if (!a.recibo) return ["Ajuste preparado", ` por ${a.preparado_por ?? "—"}, sin registrar: ${a.motivo}.`];
  if (a.anulado) return ["Ajuste anulado", ` (${a.recibo}): la diferencia sigue sin regularizar. Cuenta la caja de nuevo.`];
  return ["Regularizado", ` con ${a.recibo}: ${a.motivo}. Registró ${a.autorizado_por ?? "—"}.`];
}

export const ETIQUETA_ESTADO: Record<string, string> = { cerrado: "Cerrado", pendiente: "Sin cerrar", recontado: "Recontado" };

// Motivo de una anulación: lo mismo que exige la base (3 a 300 letras); devuelve el texto limpio o el mensaje.
export function motivoAnulacion(texto: string): { ok: true; motivo: string } | { ok: false; error: string } {
  const m = texto.trim().replace(/\s+/g, " "); // Enter o tabulador dentro del motivo no son caracteres válidos para la base
  if (m.length < 3) return { ok: false, error: "Escribe el motivo de la anulación (al menos 3 letras)." };
  if (m.length > 300) return { ok: false, error: "El motivo admite hasta 300 caracteres." };
  return { ok: true, motivo: m };
}

// Un conteo «sin cerrar» que esta pantalla muestra pero que la base ya no tiene como pendiente (otra persona lo cerró o lo reemplazó).
export const conteoObsoleto = (c: { estado: string } | null, vigenteId: string | null) => c !== null && c.estado === "pendiente" && vigenteId === null;
