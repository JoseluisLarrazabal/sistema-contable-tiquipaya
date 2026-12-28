// Tipo de cambio oficial (TCO) que publica el Banco Central. Solo se muestra y se propone: la tasa contable es la que alguien registra.
export const PAGINA_BCB = "https://www.bcb.gob.bo/bcb_tco_publico_ultima_cotizacion.php";

const MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];

// La página trae una fila por día: <td>lunes 28 de diciembre de 2026</td><td>11,68</td>. Vale solo la de la fecha pedida: sin ella, null.
export function tasaEn(html: string, fecha: string): number | null {
  const [anio, mes, dia] = fecha.split("-").map(Number);
  for (const [, d, m, a, valor] of html.matchAll(/<td>[^<\d]*(\d{1,2}) de ([a-z]+) de (\d{4})\s*<\/td>\s*<td>\s*(\d{1,3},\d{1,6})\s*<\/td>/gi)) {
    if (Number(d) === dia && Number(a) === anio && MESES.indexOf(m.toLowerCase().replace("setiembre", "septiembre")) === mes - 1) {
      return Number(valor.replace(",", ".")) || null;
    }
  }
  return null;
}

// La evidencia que se propone. Lleva el valor y la fecha: guardarTasa la rechaza si se cambió uno de los dos y ella quedó igual.
const EVIDENCIA = "Página del BCB: tipo de cambio oficial de ";
export const evidenciaBcb = (fecha: string, valor: number) => `${EVIDENCIA}${String(valor).replace(".", ",")} el ${fecha.split("-").reverse().join("/")}`;
export const evidenciaAjena = (evidencia: string, fecha: string, valor: number) => evidencia.startsWith(EVIDENCIA) && evidencia !== evidenciaBcb(fecha, valor);

// null si la página no responde, cambió o todavía no trae esa fecha. Cada servidor recuerda lo leído media hora, y un fallo un minuto:
// con el BCB caído, la barra no espera en cada pantalla.
let leida: { fecha: string; valor: number | null; hasta: number } | undefined;
export async function tasaOficial(fecha: string): Promise<number | null> {
  if (leida?.fecha === fecha && Date.now() < leida.hasta) return leida.valor;
  let valor: number | null = null;
  try {
    const r = await fetch(PAGINA_BCB, { cache: "no-store", signal: AbortSignal.timeout(3000) });
    if (r.ok) valor = tasaEn(await r.text(), fecha);
    if (valor === null) console.error(`bcb: sin tasa del ${fecha} (HTTP ${r.status})`);
  } catch (e) {
    console.error(`bcb: ${e instanceof Error ? e.message : e}`);
  }
  leida = { fecha, valor, hasta: Date.now() + (valor === null ? 60_000 : 1_800_000) };
  return valor;
}
