import type { EnvioCobro } from "./cobro-entrada.ts";
import { cuantas, rangoDeSemanas } from "./cobro-vehiculo.ts";
import { aCentavos } from "./dinero.ts";
import { listaSemanas, type Semana } from "./semanas.ts";

// En un reintento (la respuesta se perdió) manda lo enviado la primera vez, con la misma clave: ni los datos releídos ni el precio de hoy
// lo cambian. Solo en edición se envía lo calculado con lo que se ve. El efectivo se valida contra el total de lo que se envía.
export function cobroAEnviar(fase: "edicion" | "pendiente", guardado: EnvioCobro | null, calculado: EnvioCobro | null): { envio: EnvioCobro; totalCent: number } | null {
  const envio = fase === "pendiente" ? guardado : calculado;
  return envio ? { envio, totalCent: aCentavos(envio.total) } : null;
}

// Varias semanas de frecuencia salen en un solo recibo: una sola línea, con las semanas y el total.
export function lineaDeFrecuencias(lunes: string[], semanas: Semana[]): string {
  const elegidas = lunes.map((l) => semanas.find((x) => x.lunes === l)).filter((s) => s !== undefined);
  const lista = elegidas.length === lunes.length ? `: ${listaSemanas(elegidas, semanas[0]?.gestion)}` : ""; // tras releer puede faltar alguna
  return `Frecuencia · ${lunes.length} semanas${lista}`;
}

// Detalle de un cobro de hojas, en centavos. Las ya transcurridas (las primeras atraso.n, van en orden) salen en una sola línea y sin hoja.
export function lineasDeHojas(lunes: string[], semanas: Semana[], precio: number, atraso?: { n: number; precio: number }): { t: string; v: number }[] {
  const base = semanas[0]?.gestion;
  const de = (l: string) => semanas.find((x) => x.lunes === l);
  const n = atraso?.n ?? 0;
  const pasadas = lunes.slice(0, n).map(de).filter((s) => s !== undefined);
  const rangos = [...new Set(pasadas.map((s) => s.gestion))].map((g) => `${rangoDeSemanas(pasadas.filter((s) => s.gestion === g))}${g !== base ? ` de ${g}` : ""}`);
  const lista = n > 0 && pasadas.length === n ? `: ${rangos.join(" · ")}` : ""; // tras releer puede faltar alguna
  return [
    ...(atraso && n > 0 ? [{ t: `${n === 1 ? "1 semana atrasada" : `${n} semanas atrasadas`}, sin hoja de ruta${lista}`, v: n * atraso.precio }] : []),
    ...lunes.slice(n).map((l) => {
      const s = de(l);
      return { t: s ? `Hoja semana ${s.semana}${s.gestion !== base ? ` de ${s.gestion}` : ""}` : `Hoja del ${l}`, v: precio };
    }),
  ];
}

// Las líneas del panel de un cobro ya enviado, en centavos: salen de lo enviado, no de lo que se relea. Cada semana no atrasada vale lo que queda
// del total entre las que son.
export function lineasDeEnvio(e: EnvioCobro, semanas: Semana[]): { t: string; v: number }[] {
  const base = semanas[0]?.gestion;
  switch (e.modo) {
    case "hoja": {
      const atraso = e.atraso ? e.atraso.n * e.atraso.precio : 0;
      const hojas = e.lunes.length - (e.atraso?.n ?? 0);
      const unidad = hojas ? Math.round((aCentavos(e.total) - atraso - (e.ahorro ? aCentavos(e.ahorro) : 0)) / hojas) : 0;
      return lineasDeHojas(e.lunes, semanas, unidad, e.atraso);
    }
    case "frecuencia_semanal": {
      if (e.lunes.length > 1) return [{ t: lineaDeFrecuencias(e.lunes, semanas), v: aCentavos(e.total) }];
      const s = semanas.find((x) => x.lunes === e.lunes[0]);
      return [{ t: s ? `Frecuencia semana ${s.semana}${s.gestion !== base ? ` de ${s.gestion}` : ""}` : `Frecuencia del ${e.lunes[0]}`, v: aCentavos(e.total) }];
    }
    case "frecuencia_anual": return [{ t: `Frecuencia anual ${e.gestion}`, v: aCentavos(e.total) }];
    case "nivelacion": return [{ t: `Nivelación ${e.gestion}${e.cantidad ? ` · ${cuantas(e.cantidad, e.unidad ?? "hojas")}` : ""}`, v: aCentavos(e.total) }];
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
