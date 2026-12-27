import { formatearFecha } from "./buscar.ts";
import { aCentavos } from "./dinero.ts";

// Lo que devuelven public.estados_financieros, flujo_efectivo, cambios_patrimonio y notas_eeff. La base decide el contenido:
// a CON no le llegan rubros ni cuentas (ni grupos fuera de activo y pasivo).
export type CuentaEeff = { codigo: string; nombre: string; plan: string; total: number; contrario: boolean };
export type Grupo = { nombre?: string; total: number; rubros?: { nombre: string; total: number; cuentas: CuentaEeff[] }[] };
export type Seccion = { total: number; grupos?: Grupo[] };
export type Estados = {
  corte: string; desde: string; vacio: boolean; inicio_libro: string | null; cerrada: boolean;
  activo: Seccion; pasivo: Seccion; patrimonio: Seccion & { registrado: number; resultado_gestion: number; resultado_anterior: number };
  ingresos: Seccion; costos: Seccion; gastos: Seccion;
  excedente: number; pasivo_patrimonio: number; cuadra: boolean;
  avisos: {
    sin_rubro: number; contrarios: number; rubros_en_dos_grupos: number; rubros_repetidos?: string[];
    mezclan: number; cambio_plan: boolean; reversiones_anteriores: number; pendientes: { cantidad: number; atascadas: number };
  };
};
export type Movida = { rubro: string; codigo: string; nombre: string; entradas: number; salidas: number };
export type Actividad = { entradas: number; salidas: number; neto: number; cuentas?: Movida[] };
export type Flujo = {
  corte: string; desde: string; inicial: number; variacion: number; final: number; cuadra: boolean;
  operacion: Actividad; inversion: Actividad; financiamiento: Actividad; cambio: Actividad;
};
type Cambio = { inicial: number; resultado: number; cierre: number; otros: number; final: number };
export type Patrimonio = Cambio & { corte: string; desde: string; cuentas?: (Cambio & { codigo: string | null; nombre: string | null })[] };
export type Nota = { id: string; numero: number; estado: keyof typeof ESTADOS_NOTA; titulo: string; texto: string };
export const ESTADOS_NOTA = { general: "Todos los estados", balance: "Balance General", resultados: "Estado de Resultados", flujo: "Estado de Flujos de Efectivo", patrimonio: "Estado de Cambios en el Patrimonio" };
export const ACTIVIDADES = [["operacion", "Actividades de operación"], ["inversion", "Actividades de inversión"], ["financiamiento", "Actividades de financiamiento"]] as const;

// La gestión anterior tal como se emitió, guardada en la misma copia.
export type Anterior = { estados: Estados; flujo: Flujo; patrimonio: Patrimonio; version: number };

// Lo que devuelve public.eeff_emitido: la copia fija de la aprobación.
export type Emitido = {
  gestion: number; numero: number; org: string; firmante: string; matricula: string; aprobada_en: string; emitida_en: string; reemplazada_por: number | null;
  estados: Estados; flujo: Flujo; patrimonio: Patrimonio; notas: Nota[]; anterior?: Anterior;
};

// Los nombres formales de lo emitido.
export const TITULOS = {
  balance: "Balance General (Estado de Situación Financiera)", resultados: "Estado de Resultados", flujo: "Estado de Flujos de Efectivo",
  patrimonio: "Estado de Cambios en el Patrimonio", notas: "Notas a los Estados Financieros",
};

export function notaAnterior({ estados: d, version }: Anterior): string {
  const anio = d.corte.slice(0, 4);
  const origen = `Las cifras de ${anio} son las de los estados emitidos, versión ${version}.`;
  return d.inicio_libro && d.inicio_libro > d.desde && d.inicio_libro <= d.corte ? `${origen} El libro de ${anio} empieza el ${formatearFecha(d.inicio_libro)}.` : origen;
}

// Una cifra por columna: la gestión y, con comparativo, la anterior. null: ese año no la tiene.
export type Cifras = (number | null)[];
export type GrupoUnido = { nombre?: string; cifras: Cifras; rubros: { nombre: string; cifras: Cifras; cuentas: { codigo: string; nombre: string; cifras: Cifras }[] }[] };

// Junta por clave las filas de cada año, en el orden del primero; lo que solo está en otro va al final.
function unir<T extends { total: number }>(anios: T[][], clave: (x: T) => string) {
  const filas = new Map<string, T[][]>();
  anios.forEach((lista, i) => lista.forEach((x) => {
    const k = clave(x);
    if (!filas.has(k)) filas.set(k, anios.map(() => []));
    filas.get(k)![i].push(x);
  }));
  return [...filas.values()].map((de) => ({ x: de.flat()[0], de, cifras: de.map((l) => (l.length ? l.reduce((s, x) => s + aCentavos(x.total), 0) / 100 : null)) }));
}

// Por nombre de grupo y de rubro. Entre años una cuenta es su código y su nombre (el plan puede cambiar); dentro de uno solo, su código y su plan.
export function unirSeccion(...secciones: Seccion[]): GrupoUnido[] {
  const grupos: GrupoUnido[] = unir(secciones.map((s) => s.grupos ?? []), (g) => (g.nombre ?? "").trim().toLowerCase()).map((g) => ({
    nombre: g.x.nombre, cifras: g.cifras,
    rubros: unir(g.de.map((l) => l.flatMap((x) => x.rubros ?? [])), (r) => r.nombre).map((r) => ({
      nombre: r.x.nombre, cifras: r.cifras,
      cuentas: unir(r.de.map((l) => l.flatMap((x) => x.cuentas)), (c) => `${c.codigo}|${secciones.length > 1 ? c.nombre : c.plan}`)
        .map((c) => ({ codigo: c.x.codigo, nombre: c.x.nombre, cifras: c.cifras })),
    })),
  }));
  if (secciones.length < 2) return grupos; // de un año ya viene ordenado por la base
  // Lo que solo está en el otro año vuelve a su sitio: por código de cuenta, y lo «Sin grupo» al final.
  const orden = (a = "", b = "") => (a < b ? -1 : a > b ? 1 : 0);
  for (const g of grupos) {
    for (const r of g.rubros) r.cuentas.sort((a, b) => orden(a.codigo, b.codigo));
    g.rubros.sort((a, b) => orden(a.cuentas[0]?.codigo, b.cuentas[0]?.codigo));
  }
  return grupos.sort((a, b) => Number(a.nombre === undefined) - Number(b.nombre === undefined) || orden(a.rubros[0]?.cuentas[0]?.codigo, b.rubros[0]?.cuentas[0]?.codigo));
}
