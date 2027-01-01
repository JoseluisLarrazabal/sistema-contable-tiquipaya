"use client";

import { BotonReimprimir } from "@/components/boton-reimprimir";
import { useImprimir } from "../../../cuentas/use-imprimir";

export function ImprimirDelAsiento({ operacion_id, texto, egreso }: { operacion_id: string; texto: string; egreso: boolean }) {
  const imp = useImprimir();
  return (
    <>
      <BotonReimprimir recibo={texto} texto={egreso ? "Imprimir comprobante" : "Imprimir recibo"} disabled={imp.imprimiendo} onClick={() => imp.imprimir(operacion_id)} />
      {imp.error && <p className="err" role="alert">{imp.error}</p>}
      {imp.hoja}
    </>
  );
}
