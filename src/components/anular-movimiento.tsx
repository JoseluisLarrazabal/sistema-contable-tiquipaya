"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { AnularRecibos } from "@/components/anular-recibos";

// Botón «Anular» de una fila de los movimientos de /caja: abre la ventana de anulación y, al terminar, recarga la página.
export function AnularMovimiento({ operacion, recibo }: { operacion: string; recibo: string }) {
  const [abierto, setAbierto] = useState(false);
  const ir = useRouter();
  return (
    <>
      <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${recibo}`} onClick={() => setAbierto(true)}>Anular</button>
      <AnularRecibos destino={abierto ? { operacion } : null} alCerrar={() => setAbierto(false)} alAnular={() => ir.refresh()} />
    </>
  );
}
