import { redirect } from "next/navigation";

export type Material = { codigo: string; nombre: string; activo: boolean; precio: number | null; cantidad: number; valor: number; cuenta: string; minimo: number | null; unidad: string; tipo: string | null };
export type MaterialPeriodo = { codigo: string; nombre: string; activo: boolean; unidad: string; inicial: number; inicial_valor: number;
  entro: number; entro_valor: number; salio: number; salio_valor: number; final: number; final_valor: number };
// Las mismas que admite app.existencia.unidad.
export const UNIDADES = ["Unidad", "Pieza", "Par", "Juego", "Docena", "Paquete", "Caja", "Rollo", "Metro", "Litro", "Kilo"];
// Los tipos con los que empezó (CEO, 31-dic); uno nuevo se agrega escribiéndolo en el artículo.
const TIPOS_MATERIAL = ["Letrero grande", "Letrero pequeño", "Otros letreros", "Panter grande", "Panter pequeño", "Libreta", "Logo"];
export const tiposUsados = (filas: { tipo?: string | null }[]) => [...new Set(filas.flatMap((f) => f.tipo ?? []))].sort((a, b) => a.localeCompare(b, "es"));
export function tiposParaElegir(filas: { tipo?: string | null }[]) {
  const usados = tiposUsados(filas);
  return [...usados, ...TIPOS_MATERIAL.filter((t) => !usados.some((u) => u.toLowerCase() === t.toLowerCase()))];
}
export type Movimiento = {
  fecha: string; hora: string; clase: "inicial" | "compra" | "venta" | "ajuste" | "valoracion" | "anulacion"; referencia: string; cantidad: number; valor: number;
  saldo_cantidad: number; saldo_valor: number; operacion_id: string | null; obligacion_id: string | null; anulable_como: "recibo" | "deuda" | "inicial" | null;
  respaldo: string | null; asiento_id: string | null; asiento_numero: number | null;
};

export function exigirLectura(error: { code?: string; message: string } | null | undefined) {
  if (!error) return;
  if (error.code === "42501") redirect("/sin-acceso");
  if (error.code?.startsWith("PGRST30")) redirect("/entrar");
  throw new Error(error.message);
}
