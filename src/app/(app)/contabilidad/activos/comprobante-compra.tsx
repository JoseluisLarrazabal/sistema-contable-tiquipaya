"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { AnularRecibos } from "@/components/anular-recibos";
import { useImprimir } from "../../cuentas/use-imprimir";

// El comprobante de la compra en la ficha: se reimprime y, si la compra está mal, se anula como cualquier egreso.
export function ComprobanteCompra({ operacion, comprobante, anulable }: { operacion: string; comprobante: string; anulable: boolean }) {
  const imp = useImprimir();
  const [anular, setAnular] = useState(false);
  const ir = useRouter();
  return (
    <>
      <p className="frm-pie">
        <button type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(operacion)}>{imp.imprimiendo ? "Preparando…" : `Imprimir ${comprobante}`}</button>
        {anulable && <button type="button" className="enlace enlace-peligro" onClick={() => setAnular(true)}>Anular la compra</button>}
      </p>
      <p className="err" role="alert">{imp.error}</p>
      <AnularRecibos destino={anular ? { operacion } : null} alCerrar={() => setAnular(false)} alAnular={() => ir.refresh()} />
      {imp.hoja}
    </>
  );
}
