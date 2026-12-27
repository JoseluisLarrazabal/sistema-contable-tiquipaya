"use client";

import { useState } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import { anioDe, clavePeriodo, periodosGestion } from "@/lib/libros";

// Gestión y periodo rellenan Desde y Hasta; escribir las fechas a mano también vale. Al servidor solo van las dos fechas.
export function PeriodoLibro({ desde: d0, hasta: h0, hoy, anios }: { desde: string; hasta: string; hoy: string; anios: number[] }) {
  const [{ desde, hasta }, setPeriodo] = useState({ desde: d0, hasta: h0 });
  const clave = clavePeriodo(desde, hasta, hoy);
  const anio = anioDe(desde, hoy);
  const elegir = (a: number, k: string) => {
    const lista = periodosGestion(a, hoy);
    const o = lista.find((x) => x.clave === k) ?? lista[0];
    if (o) setPeriodo({ desde: o.desde, hasta: o.hasta });
  };
  return (
    <>
      <div className="field lib-corto"><label htmlFor="lib-gestion">Gestión</label>
        <select id="lib-gestion" className="input" value={anios.includes(anio) ? anio : ""} onChange={(e) => elegir(Number(e.target.value), clave)}>
          {!anios.includes(anio) && <option value="" disabled>Elige</option>}
          {anios.map((a) => <option key={a}>{a}</option>)}
        </select>
      </div>
      <div className="field"><label htmlFor="lib-periodo">Periodo</label>
        <select id="lib-periodo" className="input" value={clave} onChange={(e) => elegir(anio, e.target.value)}>
          <option value="fechas" disabled>Fechas elegidas</option>
          {periodosGestion(anio, hoy).map((o) => <option key={o.clave} value={o.clave}>{o.etiqueta}</option>)}
        </select>
      </div>
      <div className="field"><label htmlFor="lib-desde">Desde</label>
        <FechaTexto id="lib-desde" name="desde" autoComplete="off" className="input" value={desde} max={hoy} required onChange={(e) => setPeriodo({ desde: e.target.value, hasta })} /></div>
      <div className="field"><label htmlFor="lib-hasta">Hasta</label>
        <FechaTexto id="lib-hasta" name="hasta" autoComplete="off" className="input" value={hasta} max={hoy} required onChange={(e) => setPeriodo({ desde, hasta: e.target.value })} /></div>
    </>
  );
}
