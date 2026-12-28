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

// null si la página no responde, cambió o todavía no trae esa fecha. Se consulta como mucho cada media hora entre todos los usuarios.
export async function tasaOficial(fecha: string): Promise<number | null> {
  try {
    const r = await fetch(PAGINA_BCB, { next: { revalidate: 1800 }, signal: AbortSignal.timeout(5000) });
    const valor = r.ok ? tasaEn(await r.text(), fecha) : null;
    if (valor === null) console.error(`bcb: sin tasa del ${fecha} (HTTP ${r.status})`);
    return valor;
  } catch (e) {
    console.error(`bcb: ${e instanceof Error ? e.message : e}`);
    return null;
  }
}
