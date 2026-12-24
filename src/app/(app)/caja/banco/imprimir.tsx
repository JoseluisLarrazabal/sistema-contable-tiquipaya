"use client";

import { useImprimir } from "../../cuentas/use-imprimir";

export function Imprimir({ operacion, comprobante }: { operacion: string; comprobante: string }) {
  const imp = useImprimir();
  return (
    <>
      <button type="button" className="enlace" disabled={imp.imprimiendo} aria-label={`Imprimir ${comprobante}`} onClick={() => void imp.imprimir(operacion)}>Imprimir</button>
      {imp.error && <span className="err" role="alert">{imp.error}</span>}
      {imp.hoja}
    </>
  );
}
