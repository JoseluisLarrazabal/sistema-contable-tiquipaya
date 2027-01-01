"use client";

import { BotonReimprimir } from "@/components/boton-reimprimir";
import { useImprimir } from "../../../cuentas/use-imprimir";

// Qué se ofrece (y a quién) lo decide asiento_ficha.
export function ImprimirDelAsiento({ operacion_id, texto, egreso, hoja }: { operacion_id: string; texto: string; egreso: boolean; hoja?: boolean }) {
  const imp = useImprimir();
  return (
    <>
      <BotonReimprimir recibo={texto} texto={hoja ? "Imprimir hoja de ruta" : egreso ? "Imprimir comprobante" : "Imprimir recibo"} disabled={imp.imprimiendo} onClick={() => imp.imprimir(operacion_id, hoja)} />
      {imp.error && <p className="err" role="alert">{imp.error}</p>}
      {imp.hoja}
    </>
  );
}
