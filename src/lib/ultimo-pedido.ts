// Solo vale la respuesta del último pedido: la de uno anterior que llega tarde (o falla tarde) se descarta con null.
export function soloElUltimo() {
  let turno = 0;
  return async <T>(pedir: () => Promise<T>): Promise<{ v: T } | null> => {
    const mio = ++turno;
    try {
      const v = await pedir();
      return mio === turno ? { v } : null;
    } catch (e) {
      if (mio !== turno) return null;
      throw e;
    }
  };
}
