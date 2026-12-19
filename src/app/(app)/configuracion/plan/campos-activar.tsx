"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";
import { formatearFecha } from "@/lib/buscar";

export type Borrador = { id: string; etiqueta: string };

// La casilla (con key = plan y fecha) vuelve a quedar sin marcar si cambia cualquiera de los dos: no confirma otra cosa que lo escrito.
export function CamposActivar({ borradores, desdeInicial }: { borradores: Borrador[]; desdeInicial: string }) {
  const id = useId();
  const [plan, setPlan] = useState("");
  const [desde, setDesde] = useState(desdeInicial);
  const valido = !!plan && /^\d{4}-\d{2}-01$/.test(desde);
  const clave = `${plan}|${desde}`;
  return (
    <>
      <div className="field">
        <label htmlFor={`${id}p`}>Plan en borrador</label>
        <select id={`${id}p`} name="plan" className="input" required value={plan} onChange={(e) => setPlan(e.target.value)}>
          <option value="" disabled>{borradores.length ? "Elige…" : "No hay planes en borrador"}</option>
          {borradores.map((b) => <option key={b.id} value={b.id}>{b.etiqueta}</option>)}
        </select>
      </div>
      <Campo id={`${id}d`} name="desde" type="date" etiqueta="Rige desde" required value={desde} onChange={(e) => setDesde(e.target.value)}
        ayuda="El primer día de un mes, posterior a la vigencia de los planes ya activos. Para cobrar hoy tiene que ser este mes o antes." />
      <div className="field cfg-confirma">
        {valido
          ? <label key={clave}><input type="checkbox" name="confirmo" value={clave} required /> Confirmo: activar este plan desde el <b>{formatearFecha(desde)}</b>.</label>
          : <span className="hint">Elige el plan y un día 1 para poder confirmar.</span>}
      </div>
    </>
  );
}
