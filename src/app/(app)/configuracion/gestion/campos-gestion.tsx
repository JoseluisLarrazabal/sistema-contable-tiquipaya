"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";

// La casilla (con key = el año) vuelve a quedar sin marcar si se cambia el año: no confirma uno distinto del escrito.
// La casilla aparece al escribir un año de cuatro cifras y confirma ese año: abrir una gestión no se puede deshacer.
export function CamposGestion({ inicial, ayuda }: { inicial: string; ayuda: string }) {
  const [anio, setAnio] = useState(inicial);
  const id = useId();
  const valido = /^\d{4}$/.test(anio);
  return (
    <>
      <Campo id={`${id}a`} name="anio" etiqueta="Año" inputMode="numeric" required maxLength={4} value={anio} onChange={(e) => setAnio(e.target.value.trim())} ayuda={ayuda} />
      <div className="field cfg-confirma">
        {valido
          ? <label key={anio}><input type="checkbox" name="confirmo" value={anio} required /> Confirmo: abrir la gestión <b>{anio}</b>. No se puede deshacer.</label>
          : <span className="hint">Escribe el año de cuatro cifras para poder confirmar.</span>}
      </div>
    </>
  );
}
