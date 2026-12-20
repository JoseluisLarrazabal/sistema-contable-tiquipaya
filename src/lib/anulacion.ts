// Reglas de la ventana de anulación y del estado de un cobro, sin React.

// Qué recibos aparecen marcados al abrir. Un recibo suelto (operacion) abre solo ese: el resto del cobro se ofrece sin marcar.
export function marcasIniciales(destino: { operacion: string } | { grupo: string }, recibos: { operacion_id: string; anulable: boolean }[]): Set<string> {
  const anulables = recibos.filter((r) => r.anulable);
  return new Set((("operacion" in destino) ? anulables.filter((r) => r.operacion_id === destino.operacion) : anulables).map((r) => r.operacion_id));
}

// El error del servidor que dice que otra pantalla ya anuló el recibo: la lista de esta pantalla está vieja.
export const yaAnulado = (error: string) => /ya está anulado/.test(error);

export type EstadoCobro = "vigente" | "parcial" | "anulado";
export function estadoCobro(recibos: { anulado: boolean }[]): EstadoCobro {
  const n = recibos.filter((r) => r.anulado).length;
  return n === 0 ? "vigente" : n === recibos.length ? "anulado" : "parcial";
}

// Marca como anulados los recibos con esos ids; el resto queda igual.
export function marcarAnulados<T extends { operacion_id: string; anulado: boolean }>(recibos: T[], ids: string[]): T[] {
  return recibos.map((r) => (ids.includes(r.operacion_id) && !r.anulado ? { ...r, anulado: true } : r));
}
