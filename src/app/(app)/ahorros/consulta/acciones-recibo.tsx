"use client";

import { AnularMovimiento } from "@/components/anular-movimiento";
import { BotonReimprimir } from "@/components/boton-reimprimir";
import { useImprimir } from "../../cuentas/use-imprimir";

// Reimprimir y, quien puede, anular un recibo de ahorro, también los sueltos de antes de la regla «solo con la hoja».
export function AccionesRecibo({ operacion, recibo, anulado, puedeAnular = false }: { operacion: string; recibo: string; anulado: boolean; puedeAnular?: boolean }) {
  const imp = useImprimir();
  return (
    <>
      <BotonReimprimir recibo={recibo} disabled={imp.imprimiendo} onClick={() => void imp.imprimir(operacion)} />
      {puedeAnular && !anulado && <AnularMovimiento operacion={operacion} recibo={recibo} />}
      <span className="err" role="alert">{imp.error}</span>
      {imp.hoja}
    </>
  );
}
