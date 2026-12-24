// Repite contabilizar_pendientes (un lote por llamada) con el criterio que documenta la RPC:
// - sigue mientras `contabilizadas` > 0;
// - con 0 y `pendientes` <= lote, lo que queda está atascado (ver v_operaciones_pendientes.motivo): se para;
// - con 0 y más pendientes que el lote, aún quedan operaciones por intentar: se sigue hasta recorrer ceil(pendientes / lote) lotes seguidos sin avance.
// - un lote que no procesa nada con pendientes que quedan: esas las tiene tomadas otra sesión (`ocupadas: "todas"`), no hay motivo que corregir;
// - un lote que procesa menos de lo que podía (min(pendientes que había, lote)): otra sesión tiene tomadas algunas (`ocupadas: "algunas"`), el resto puede tener motivo;
// - un lote que falla después de otros que sí guardaron no borra lo hecho: se devuelve el resumen con el `fallo` y quien llama refresca la pantalla. Si falla el primero se lanza.
// `topeLotes` acota una sola petición (cada lote puede tardar segundos): si se llega al tope con avance, `completo` es false y se vuelve a pulsar.
export type Lote = { procesadas: number; contabilizadas: number; pendientes: number };
export type Resumen = { contabilizadas: number; pendientes: number; completo: boolean; ocupadas?: "todas" | "algunas"; fallo?: string };

export async function contabilizarTodo(lote: () => Promise<Lote>, tamano = 200, topeLotes = 20): Promise<Resumen> {
  let hechas = 0, pendientes = 0, sinAvance = 0, algunas = false;
  const fin = (completo: boolean): Resumen => ({ contabilizadas: hechas, pendientes, completo, ...(algunas && { ocupadas: "algunas" as const }) });
  for (let i = 0; i < topeLotes; i++) {
    let r: Lote;
    try {
      r = await lote();
    } catch (e) {
      if (hechas === 0) throw e;
      return { ...fin(false), fallo: e instanceof Error ? e.message : String(e) };
    }
    hechas += r.contabilizadas;
    pendientes = r.pendientes;
    if (pendientes === 0) return { contabilizadas: hechas, pendientes, completo: true };
    if (r.procesadas === 0) return { contabilizadas: hechas, pendientes, completo: true, ocupadas: "todas" };
    if (r.procesadas < Math.min(r.pendientes + r.contabilizadas, tamano)) algunas = true;
    if (r.contabilizadas > 0) { sinAvance = 0; continue; }
    if (pendientes <= tamano) return fin(true);
    if (++sinAvance >= Math.ceil(pendientes / tamano)) return fin(true);
  }
  return fin(false);
}

// El mensaje que ve la persona tras pulsar el botón; `que(n)` dice «3 cobros» o «1 operación». Una sola instrucción por caso: nunca manda a corregir un motivo que no existe.
export function textoResumen(r: Resumen, que: (n: number) => string): { ok: string; detalle?: string[] } {
  const hechas = `Se contabilizaron ${que(r.contabilizadas)}.`;
  const quedan = `Quedan ${r.pendientes} sin asiento`;
  if (r.fallo) return { ok: `${hechas} Quedaban ${r.pendientes} sin asiento antes del fallo («${r.fallo}»). Vuelve a pulsar el botón para seguir.` };
  if (r.pendientes === 0) return { ok: `Listo: ${hechas.charAt(0).toLowerCase()}${hechas.slice(1)} No queda nada sin asiento.` };
  if (r.ocupadas === "todas") return { ok: `${hechas} ${quedan}: otra sesión las tiene tomadas en este momento. Vuelve a pulsar el botón en unos segundos.` };
  if (r.ocupadas === "algunas") return { ok: `${hechas} ${quedan}: otra sesión tiene tomadas algunas y otras no se pueden contabilizar todavía. Vuelve a pulsar el botón en unos segundos; si siguen, corrige la causa que dice el motivo.` };
  if (!r.completo) return { ok: `${hechas} ${quedan}. Vuelve a pulsar el botón para seguir.` };
  return { ok: `${hechas} ${quedan} y no se pueden contabilizar todavía: corrige la causa que dice el motivo y vuelve a intentarlo.` };
}
