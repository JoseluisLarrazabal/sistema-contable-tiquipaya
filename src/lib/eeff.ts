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
export const ESTADOS_NOTA = { general: "Todos los estados", balance: "Balance General", resultados: "Estado de Resultados", flujo: "Flujo de Efectivo", patrimonio: "Cambios en el Patrimonio" };
export const ACTIVIDADES = [["operacion", "Actividades de operación"], ["inversion", "Actividades de inversión"], ["financiamiento", "Actividades de financiamiento"]] as const;

// Lo que devuelve public.eeff_emitido: la copia fija de la aprobación.
export type Emitido = {
  gestion: number; numero: number; org: string; firmante: string; matricula: string; aprobada_en: string; emitida_en: string; reemplazada_por: number | null;
  estados: Estados; flujo: Flujo; patrimonio: Patrimonio; notas: Nota[];
};
