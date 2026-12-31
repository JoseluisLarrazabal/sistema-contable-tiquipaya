// «Plan de cuentas», Plan actual: el código con puntos, el armado del árbol y la búsqueda. Los saldos y las ramas los suma la base (plan_arbol).
import { buscarCuentas, naturalezaDe, type CuentaPlan } from "./cuentas-plan.ts";
import { dinero } from "./reportes.ts";

export type NodoPlan = CuentaPlan & { saldo: number; usos: string | null; personas: "todos" | "movimiento" | null };
export type PlanArbol = {
  hoy: string; proximo: string | null;
  plan: { id: string; codigo: string; nombre: string; vigente_desde: string } | null;
  fuera: { codigos: string; total: number } | null; dos_gestiones: boolean;
  cuentas: NodoPlan[];
};
export type Persona = { id: string; subcuenta: string; nombre: string; saldo: number };
export type Personas = { todos: boolean; pagina: number; por_pagina: number; total: number; sin_persona: number; filas: Persona[] };

// Una cuenta que resta en su grupo (la depreciación acumulada en el activo): su naturaleza es la contraria a la de su clase.
export const resta = (c: Pick<CuentaPlan, "clase" | "naturaleza">) => c.naturaleza !== naturalezaDe(c.clase);

// Lo que los saldos del árbol no dicen solos: va igual en pantalla, papel y Excel, y solo cuando pasa.
export function avisosPlan({ fuera, dos_gestiones }: Pick<PlanArbol, "fuera" | "dos_gestiones">): string[] {
  return [
    ...(fuera ? [`Atención: hay saldos en cuentas que este plan no tiene (${fuera.codigos}), por Bs ${dinero(fuera.total)}. No tienen fila propia aquí.`] : []),
    ...(dos_gestiones ? ["Ingresos, costos y gastos suman también la gestión anterior, que todavía no está cerrada."] : []),
  ];
}

// El panel abierto bajo una fila. null: se cerró a propósito; sin elegir (undefined): manda lo buscado.
export type Abierta = { id: string; que: "cambiar" | "personas" };

// Con los cambios del plan cerrados, el de cambios se quita (y no vuelve solo al abrirlos). «Personas» no depende de eso.
export const panelPuesto = <T extends Abierta | null | undefined>(a: T, cambia: boolean) => (!cambia && a?.que === "cambiar" ? null : a);

// La flecha de una fila. `tapada`: su panel de cambios está abierto encima de las cuentas de dentro, así que se dejan a la vista, nunca se pliegan.
export function alternarPlegado(cerradas: ReadonlySet<string>, id: string, tapada: boolean): Set<string> {
  const s = new Set(cerradas);
  if (!s.delete(id) && !tapada) s.add(id);
  return s;
}

// Por nivel del código: 1, 2, 3, 5 y 7 cifras.
export const NIVELES_PLAN = ["Clase", "Grupo", "Subgrupo", "Cuenta", "Subcuenta"];

// 1110101 → 1.1.1.01.01, como lo escribe el CEO; se guarda sin puntos.
export const conPuntos = (codigo: string) => [codigo.slice(0, 1), codigo.slice(1, 2), codigo.slice(2, 3), codigo.slice(3, 5), codigo.slice(5)].filter(Boolean).join(".");

export type FilaArbol = NodoPlan & { padres: string[]; rama: boolean };

// En orden de código, cada cuenta con los ids de las que la contienen.
export function armarArbol(cuentas: NodoPlan[]): FilaArbol[] {
  const porCodigo = new Map(cuentas.map((c) => [c.codigo, c.id]));
  const filas = [...cuentas].sort((a, b) => (a.codigo < b.codigo ? -1 : 1)).map((c) => ({
    ...c, rama: false,
    padres: [1, 2, 3, 5].filter((l) => l < c.codigo.length).flatMap((l) => porCodigo.get(c.codigo.slice(0, l)) ?? []),
  }));
  const ramas = new Set(filas.flatMap((f) => f.padres));
  for (const f of filas) f.rama = ramas.has(f.id);
  return filas;
}

// Un código de cuenta o de persona (con o sin puntos), o un nombre. De una persona (2140101-0007) halla su cuenta y devuelve lo que hay que buscar en ella.
export function buscarEnArbol(cuentas: NodoPlan[], texto: string): { halladas: NodoPlan[]; persona?: string } {
  const q = texto.trim();
  const m = /^([\d.\s]+)(-[\d-]*)?$/.exec(q);
  if (!m) return { halladas: buscarCuentas(cuentas, q) as NodoPlan[] };
  const codigo = m[1].replace(/[.\s]/g, "");
  // Con el guion y todavía sin número se sigue buscando la cuenta: no hay a quién pedir.
  if (!/\d/.test(m[2] ?? "")) return { halladas: cuentas.filter((c) => c.codigo.startsWith(codigo)) };
  return { halladas: cuentas.filter((c) => c.codigo === codigo && c.personas), persona: `${codigo}${m[2]}` };
}

// Las filas que se ven: lo hallado con las que lo contienen. Las apagadas, solo si se piden.
export function filasVisibles(filas: FilaArbol[], texto: string, apagadas: boolean): { filas: FilaArbol[]; halladas: number; ocultas: number; persona?: string } {
  const { halladas, persona } = buscarEnArbol(filas, texto);
  const vistas = halladas.filter((c) => apagadas || c.activa) as FilaArbol[];
  const ids = new Set(vistas.flatMap((f) => [f.id, ...f.padres]));
  return { filas: filas.filter((f) => ids.has(f.id)), halladas: vistas.length, ocultas: halladas.length - vistas.length, persona };
}
