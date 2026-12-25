// Ahorro habitual en Cobrar (AHO-06). Importes en centavos.

// Como se escribe en el campo: sin separador de miles, que parsearMonto no admite.
export const textoAhorro = (centavos: number) => (centavos % 100 ? (centavos / 100).toFixed(2).replace(".", ",") : String(centavos / 100));

// Lo que muestra el campo «Ahorro», que es lo único que se cobra. manual: lo escrito a mano para este cobro (null = no se tocó); manda aunque
// cambien las semanas, también vacío. Sin tocar, semanas × habitual. ofrece = false (sin campo a la vista): nada.
export function campoAhorro(ofrece: boolean, manual: string | null, habitual: number | null, semanas: number): string {
  if (!ofrece) return "";
  return manual ?? (habitual && semanas > 0 ? textoAhorro(habitual * semanas) : "");
}

// Lo que quedaría como habitual si se guarda lo que hay en el campo para esas semanas; null si no se reparte en partes iguales.
export function porSemana(centavos: number, semanas: number): number | null {
  return semanas > 0 && centavos % semanas === 0 && centavos / semanas >= 10 ? centavos / semanas : null;
}
