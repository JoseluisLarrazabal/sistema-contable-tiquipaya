"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { AnularAsiento, type Asiento } from "@/components/anular-asiento";
import { anularInicial } from "./acciones";

export function AnularInicial({ asiento }: { asiento: Asiento }) {
  const [abierto, setAbierto] = useState(false);
  const ir = useRouter();
  return (
    <>
      <button type="button" className="enlace enlace-peligro" aria-label={`Anular la existencia inicial, asiento ${asiento.numero}`} onClick={() => setAbierto(true)}>Anular</button>
      <AnularAsiento anular={anularInicial} efecto="No se borra nada: se crea la anulación con la fecha de hoy, salen las unidades cargadas y puedes cargarlas de nuevo."
        asiento={abierto ? asiento : null} alCerrar={() => setAbierto(false)} alAnular={() => ir.refresh()} />
    </>
  );
}
