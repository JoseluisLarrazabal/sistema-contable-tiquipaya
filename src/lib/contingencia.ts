import { esFechaReal } from "./cobro-entrada.ts";
import { UUID } from "./socios-entrada.ts";

// Recibo del talonario de contingencia: se registra después, con su fecha, su número y quién cobró. Lo comprueba y lo aplica la base.
export type Papel = { fecha: string; usuario: string; numero: string };

export const papelValido = (p: Papel | null | undefined) =>
  !p || (esFechaReal(p.fecha) && typeof p.usuario === "string" && UUID.test(p.usuario) && typeof p.numero === "string" && p.numero.length <= 40);

// Un envío sin respuesta se guarda por fecha y por quien cobró: nunca se retoma en el recibo de otro día o de otra caja.
export const llaveDe = (llave: string, papel: Papel | null) => (papel ? `${llave}-talonario-${papel.fecha}-${papel.usuario}` : llave);

// La misma llamada de cobro, envuelta si viene del talonario.
export function conPapel(rpc: string, args: Record<string, unknown>, papel?: Papel | null): [string, Record<string, unknown>] {
  return papel ? ["registrar_contingencia", { p_fecha: papel.fecha, p_usuario: papel.usuario, p_numero: papel.numero, p_funcion: rpc, p_args: args }] : [rpc, args];
}
