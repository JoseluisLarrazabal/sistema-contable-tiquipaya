import type { EnvioCobro } from "./cobro-entrada.ts";
import { aCentavos } from "./dinero.ts";
import type { Semana } from "./semanas.ts";

// En un reintento (la respuesta se perdió) manda lo enviado la primera vez, con la misma clave: ni los datos releídos ni el precio de hoy
// lo cambian. Solo en edición se envía lo calculado con lo que se ve. El efectivo se valida contra el total de lo que se envía.
export function cobroAEnviar(fase: "edicion" | "pendiente", guardado: EnvioCobro | null, calculado: EnvioCobro | null): { envio: EnvioCobro; totalCent: number } | null {
  const envio = fase === "pendiente" ? guardado : calculado;
  return envio ? { envio, totalCent: aCentavos(envio.total) } : null;
}

// Las líneas del panel de un cobro ya enviado, en centavos: salen de lo enviado, no de lo que se relea. Con un precio uniforme, cada semana vale (total - ahorro) / semanas.
export function lineasDeEnvio(e: EnvioCobro, semanas: Semana[]): { t: string; v: number }[] {
  const base = semanas[0]?.gestion;
  switch (e.modo) {
    case "hoja": case "frecuencia_semanal": {
      const unidad = Math.round((aCentavos(e.total) - (e.modo === "hoja" && e.ahorro ? aCentavos(e.ahorro) : 0)) / e.lunes.length);
      const nombre = e.modo === "hoja" ? "Hoja" : "Frecuencia";
      return e.lunes.map((l) => {
        const s = semanas.find((x) => x.lunes === l);
        return { t: s ? `${nombre} semana ${s.semana}${s.gestion !== base ? ` de ${s.gestion}` : ""}` : `${nombre} del ${l}`, v: unidad };
      });
    }
    case "frecuencia_anual": return [{ t: `Frecuencia anual ${e.gestion}`, v: aCentavos(e.total) }];
    case "nivelacion": return [{ t: `Nivelación ${e.gestion}${e.hojas ? ` · ${e.hojas} ${e.hojas === 1 ? "hoja" : "hojas"}` : ""}`, v: aCentavos(e.total) }];
  }
}

// Paso a paso: pide páginas hasta que una venga con menos filas que el tope del servicio (PostgREST corta cada respuesta en max_rows).
export async function leerTodas<T>(pagina: (desde: number, hasta: number) => Promise<T[] | null>, tope = 1000, maxPaginas = 50): Promise<T[] | null> {
  const todas: T[] = [];
  for (let i = 0; i < maxPaginas; i++) {
    const p = await pagina(i * tope, i * tope + tope - 1);
    if (p === null) return null;
    todas.push(...p);
    if (p.length < tope) return todas;
  }
  return null; // más de maxPaginas * tope filas: no se devuelve una lista cortada sin avisar
}
