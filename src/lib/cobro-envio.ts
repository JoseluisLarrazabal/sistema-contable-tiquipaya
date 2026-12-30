import type { EnvioCobro } from "./cobro-entrada.ts";
import { cuantas, rangoDeSemanas } from "./cobro-vehiculo.ts";
import { aCentavos } from "./dinero.ts";
import { gestionBase, listaSemanas, type Semana } from "./semanas.ts";

// En un reintento (la respuesta se perdió) manda lo enviado la primera vez, con la misma clave: ni los datos releídos ni el precio de hoy
// lo cambian. Solo en edición se envía lo calculado con lo que se ve. El efectivo se valida contra el total de lo que se envía.
export function cobroAEnviar(fase: "edicion" | "pendiente", guardado: EnvioCobro | null, calculado: EnvioCobro | null): { envio: EnvioCobro; totalCent: number } | null {
  const envio = fase === "pendiente" ? guardado : calculado;
  return envio ? { envio, totalCent: aCentavos(envio.total) } : null;
}

// Varias semanas de frecuencia salen en un solo recibo: una sola línea, con las semanas y el total.
export function lineaDeFrecuencias(lunes: string[], semanas: Semana[], que = "Frecuencia"): string {
  const elegidas = lunes.map((l) => semanas.find((x) => x.lunes === l)).filter((s) => s !== undefined);
  const lista = elegidas.length === lunes.length ? `: ${listaSemanas(elegidas, gestionBase(semanas))}` : ""; // tras releer puede faltar alguna
  return `${que} · ${lunes.length} semanas${lista}`;
}

const porGestion = (semanas: Semana[], base: number | undefined) => [...new Set(semanas.map((s) => s.gestion))]
  .map((g) => `${rangoDeSemanas(semanas.filter((s) => s.gestion === g))}${g !== base ? ` de ${g}` : ""}`).join(" · ");

// Detalle de un cobro de frecuencia, en centavos: las atrasadas, una línea por gestión (cada una a su precio), y las demás juntas.
// total: lo que se cobra; otro: el precio escrito a mano, que vale para todas.
export function lineasDeFrecuencias(lunes: string[], semanas: Semana[], total: number, otro?: number | null, que = "Frecuencia"): { t: string; v: number }[] {
  if (lunes.length === 0) return [];
  const base = gestionBase(semanas);
  const elegidas = lunes.map((l) => semanas.find((x) => x.lunes === l)).filter((s) => s !== undefined);
  if (elegidas.length !== lunes.length) return [{ t: lineaDeFrecuencias(lunes, semanas, que), v: total }]; // tras releer puede faltar alguna
  const conPrecio = elegidas.filter((s) => s.precio != null);
  const sin = elegidas.length - conPrecio.length;
  const normal = sin ? Math.round((total - conPrecio.reduce((a, s) => a + (otro ?? s.precio!), 0)) / sin) : 0;
  const vale = (ss: Semana[]) => ss.reduce((a, s) => a + (otro ?? s.precio ?? normal), 0);
  const debidas = elegidas.filter((s) => s.debe);
  const resto = elegidas.filter((s) => !s.debe);
  return [
    ...[...new Set(debidas.map((s) => s.gestion))].map((g) => {
      const ss = debidas.filter((s) => s.gestion === g);
      return { t: `${ss.length === 1 ? "Semana atrasada" : `${ss.length} semanas atrasadas`}${g !== base ? ` de ${g}` : ""}: ${rangoDeSemanas(ss)}`, v: vale(ss) };
    }),
    ...(resto.length === 1 ? [{ t: `${que} semana ${resto[0].semana}${resto[0].gestion !== base ? ` de ${resto[0].gestion}` : ""}`, v: vale(resto) }]
      : resto.length ? [{ t: lineaDeFrecuencias(resto.map((s) => s.lunes), semanas, que), v: vale(resto) }] : []),
  ];
}

// Detalle de un cobro de hojas, en centavos, separado como lo pide la regla de nivelación: las ya transcurridas (las primeras atraso.n,
// van en orden y sin hoja) son nivelación de la gestión actual; las demás, venta semanal.
export function lineasDeHojas(lunes: string[], semanas: Semana[], precio: number, atraso?: { n: number; precio: number }): { t: string; v: number }[] {
  const base = gestionBase(semanas);
  const n = atraso?.n ?? 0;
  const linea = (que: string, ls: string[], v: number) => {
    const ss = ls.map((l) => semanas.find((x) => x.lunes === l)).filter((s) => s !== undefined);
    const cuales = ss.length === ls.length ? `: ${ls.length === 1 ? "semana" : "semanas"} ${porGestion(ss, base)}` : ""; // tras releer puede faltar alguna
    return { t: `${que} · ${cuantas(ls.length, "hojas")}${cuales}`, v: ls.length * v };
  };
  return [
    ...(atraso && n > 0 ? [linea("Nivelación, gestión actual", lunes.slice(0, n), atraso.precio)] : []),
    ...(lunes.length > n ? [linea("Venta semanal", lunes.slice(n), precio)] : []),
  ];
}

// Las líneas del panel de un cobro ya enviado, en centavos: salen de lo enviado, no de lo que se relea. Cada semana no atrasada vale lo que queda
// del total entre las que son.
export function lineasDeEnvio(e: EnvioCobro, semanas: Semana[]): { t: string; v: number }[] {
  const base = gestionBase(semanas);
  switch (e.modo) {
    case "hoja": {
      const atraso = e.atraso ? e.atraso.n * e.atraso.precio : 0;
      const hojas = e.lunes.length - (e.atraso?.n ?? 0);
      const ahorros = aCentavos(e.ahorro ?? 0) + aCentavos(e.ahorroNivelado ?? 0);
      const unidad = hojas ? Math.round((aCentavos(e.total) - atraso - ahorros) / hojas) : 0;
      return lineasDeHojas(e.lunes, semanas, unidad, e.atraso);
    }
    case "frecuencia_semanal": return lineasDeFrecuencias(e.lunes, semanas, aCentavos(e.total), e.precio === undefined ? null : aCentavos(e.precio), e.derecho ? "Derecho al trabajo" : undefined);
    case "frecuencia_anual": return [{ t: `Frecuencia anual ${e.gestion}`, v: aCentavos(e.total) }];
    case "nivelacion": return [{ t: `${tituloNivelacion(e.gestion, base)}${e.cantidad ? ` · ${cuantas(e.cantidad, e.unidad ?? "hojas")}` : ""}`, v: aCentavos(e.total) }];
  }
}

export const tituloNivelacion = (gestion: number, base: number | undefined) => `Nivelación, gestión ${base !== undefined && gestion >= base ? "actual" : gestion}`;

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
