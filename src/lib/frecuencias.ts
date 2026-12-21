type Fila = { placa: string | null; codigo: string; titular: string | null; debe: number };

const limpiar = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[\s-]+/g, "");

// Búsqueda simple de la lista: placa (con o sin espacio), código o titular, sin importar tildes ni mayúsculas.
export function filtrarPendientes<T extends Fila>(filas: T[], texto: string): T[] {
  const q = limpiar(texto);
  return q ? filas.filter((f) => limpiar(`${f.placa ?? ""} ${f.codigo} ${f.titular ?? ""}`).includes(q)) : filas;
}

export const totalDebe = (filas: Pick<Fila, "debe">[]) => filas.reduce((n, f) => n + f.debe, 0);
