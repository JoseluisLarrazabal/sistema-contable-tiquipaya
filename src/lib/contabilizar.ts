// Repite contabilizar_pendientes (un lote por llamada) con el criterio que documenta la RPC:
// - sigue mientras `contabilizadas` > 0;
// - con 0 y `pendientes` <= lote, lo que queda está atascado (ver v_operaciones_pendientes.motivo): se para;
// - con 0 y más pendientes que el lote, aún quedan operaciones por intentar: se sigue hasta recorrer ceil(pendientes / lote) lotes seguidos sin avance.
// `topeLotes` acota una sola petición (cada lote puede tardar segundos): si se llega al tope con avance, `completo` es false y se vuelve a pulsar.
export type Lote = { procesadas: number; contabilizadas: number; pendientes: number };
export type Resumen = { contabilizadas: number; pendientes: number; completo: boolean };

export async function contabilizarTodo(lote: () => Promise<Lote>, tamano = 200, topeLotes = 20): Promise<Resumen> {
  let hechas = 0, pendientes = 0, sinAvance = 0;
  for (let i = 0; i < topeLotes; i++) {
    const r = await lote();
    hechas += r.contabilizadas;
    pendientes = r.pendientes;
    if (pendientes === 0) return { contabilizadas: hechas, pendientes, completo: true };
    if (r.contabilizadas > 0) { sinAvance = 0; continue; }
    if (pendientes <= tamano) return { contabilizadas: hechas, pendientes, completo: true };
    if (++sinAvance >= Math.ceil(pendientes / tamano)) return { contabilizadas: hechas, pendientes, completo: true };
  }
  return { contabilizadas: hechas, pendientes, completo: false };
}
