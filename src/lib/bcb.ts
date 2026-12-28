// Tipo de cambio oficial (TCO) que publica el Banco Central. El servidor lo registra solo (src/lib/tasa.ts); lo que registre una persona manda.
export const PAGINA_BCB = "https://www.bcb.gob.bo/bcb_tco_publico_ultima_cotizacion.php";

const MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];

// La página trae una fila por día: <td>lunes 28 de diciembre de 2026</td><td>11,68</td>. Vale solo la de la fecha pedida: sin ella, null.
const FILA = /<td>[^<\d]*(\d{1,2}) de ([a-z]+) de (\d{4})\s*<\/td>\s*<td>\s*(\d{1,3},\d{1,6})\s*<\/td>/gi;
export function tasaEn(html: string, fecha: string): number | null {
  const [anio, mes, dia] = fecha.split("-").map(Number);
  for (const [, d, m, a, valor] of html.matchAll(FILA)) {
    if (Number(d) === dia && Number(a) === anio && MESES.indexOf(m.toLowerCase().replace("setiembre", "septiembre")) === mes - 1) {
      return Number(valor.replace(",", ".")) || null;
    }
  }
  return null;
}

// La evidencia del registro automático. Lleva el valor y la fecha: guardarTasa la rechaza puesta en otro valor o en otra fecha.
const EVIDENCIA = "Página del BCB: tipo de cambio oficial de ";
export const evidenciaBcb = (fecha: string, valor: number) => `${EVIDENCIA}${String(valor).replace(".", ",")} el ${fecha.split("-").reverse().join("/")}`;
export const evidenciaAjena = (evidencia: string, fecha: string, valor: number) => evidencia.startsWith(EVIDENCIA) && evidencia !== evidenciaBcb(fecha, valor);

// null si la página no responde, cambió o todavía no trae esa fecha. Cada servidor recuerda la última página buena (trae varios meses): lo
// leído vale media hora; una fecha que no está se busca de nuevo al minuto, y un fallo no borra lo que había ni se reintenta antes de un
// minuto, así con el BCB caído ninguna pantalla espera cada vez.
let pagina = "", leida = -Infinity, intento = -Infinity;
export async function tasaOficial(fecha: string): Promise<number | null> {
  const guardada = tasaEn(pagina, fecha);
  if (Date.now() - intento < 60_000 || (guardada !== null && Date.now() - leida < 1_800_000)) return guardada;
  try {
    const r = await fetch(PAGINA_BCB, { cache: "no-store", signal: AbortSignal.timeout(3000) });
    const html = r.ok ? await r.text() : "";
    if (tasaEn(html, fecha) === null) console.error(`bcb: sin tasa del ${fecha} (HTTP ${r.status})`);
    if (html.search(FILA) >= 0) [pagina, leida] = [html, Date.now()]; // una página sin ninguna tasa (mantenimiento) no reemplaza a la buena
  } catch (e) {
    console.error(`bcb: ${e instanceof Error ? e.message : e}`);
  }
  intento = Date.now();
  return tasaEn(pagina, fecha);
}
