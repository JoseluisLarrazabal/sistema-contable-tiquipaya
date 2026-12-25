// NUM-02: monto en letras de los recibos («DIEZ 00/100 Bs», o «DÓLARES ESTADOUNIDENSES»). Rango 0,10 a 999.999,99.
const UNIDADES = ["", "UNO", "DOS", "TRES", "CUATRO", "CINCO", "SEIS", "SIETE", "OCHO", "NUEVE", "DIEZ", "ONCE", "DOCE", "TRECE", "CATORCE", "QUINCE",
  "DIECISEIS", "DIECISIETE", "DIECIOCHO", "DIECINUEVE", "VEINTE", "VEINTIUNO", "VEINTIDOS", "VEINTITRES", "VEINTICUATRO", "VEINTICINCO",
  "VEINTISEIS", "VEINTISIETE", "VEINTIOCHO", "VEINTINUEVE"];
const DECENAS = ["", "", "", "TREINTA", "CUARENTA", "CINCUENTA", "SESENTA", "SETENTA", "OCHENTA", "NOVENTA"];
const CENTENAS = ["", "CIENTO", "DOSCIENTOS", "TRESCIENTOS", "CUATROCIENTOS", "QUINIENTOS", "SEISCIENTOS", "SETECIENTOS", "OCHOCIENTOS", "NOVECIENTOS"];

// 1..999
function centenas(n: number): string {
  if (n === 100) return "CIEN";
  const c = Math.floor(n / 100);
  const r = n % 100;
  const resto = r < 30 ? UNIDADES[r] : DECENAS[Math.floor(r / 10)] + (r % 10 ? " Y " + UNIDADES[r % 10] : "");
  return [CENTENAS[c], resto].filter(Boolean).join(" ");
}

export function montoEnLetras(monto: number, enDolares = false): string {
  const cent = Math.round(monto * 100);
  if (!Number.isFinite(monto) || cent < 10 || cent > 99999999) throw new RangeError("monto fuera de rango (0,10 a 999.999,99)");
  const ent = Math.floor(cent / 100);
  const miles = Math.floor(ent / 1000);
  const resto = ent % 1000;
  const partes = [miles === 0 ? "" : miles === 1 ? "MIL" : centenas(miles).replace(/UNO$/, "UN") + " MIL", resto ? centenas(resto) : ""];
  const letras = ent === 0 ? "CERO" : partes.filter(Boolean).join(" ");
  return `${letras} ${String(cent % 100).padStart(2, "0")}/100 ${enDolares ? "DÓLARES ESTADOUNIDENSES" : "Bs"}`;
}
