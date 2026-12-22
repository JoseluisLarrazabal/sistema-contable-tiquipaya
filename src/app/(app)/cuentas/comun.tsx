import { aCentavos, formatearMonto } from "@/lib/dinero";
import { ESTADOS } from "@/lib/obligaciones-entrada";
import type { Estado, Moneda } from "./datos";

export const simbolo = (m: Moneda) => (m === "USD" ? "USD" : "Bs");
export const monto = (v: number | string, m: Moneda) => `${simbolo(m)} ${formatearMonto(aCentavos(Number(v)))}`;

const CLASE: Record<Estado, string> = { pendiente: "etq", parcial: "etq etq-aviso", vencida: "etq etq-falta", pagada: "etq etq-ok", anulada: "tag-void" };
export function EtiquetaEstado({ estado }: { estado: Estado }) {
  return <span className={CLASE[estado]}>{ESTADOS[estado]}</span>;
}
