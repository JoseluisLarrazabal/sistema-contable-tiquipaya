import { redirect } from "next/navigation";

export type Material = { codigo: string; nombre: string; activo: boolean; precio: number | null; cantidad: number; valor: number; cuenta: string; minimo: number | null; unidad: string };
export type MaterialPeriodo = { codigo: string; nombre: string; activo: boolean; unidad: string; inicial: number; inicial_valor: number;
  entro: number; entro_valor: number; salio: number; salio_valor: number; final: number; final_valor: number };
// Las mismas que admite app.existencia.unidad.
export const UNIDADES = ["Unidad", "Pieza", "Par", "Juego", "Docena", "Paquete", "Caja", "Rollo", "Metro", "Litro", "Kilo"];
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
