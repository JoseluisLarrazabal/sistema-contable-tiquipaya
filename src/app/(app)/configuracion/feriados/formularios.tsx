"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { feriadosDe } from "@/lib/feriados";
import { guardarFeriados } from "../acciones";

export function ProponerFeriados({ hoy, cargados }: { hoy: string; cargados: string[] }) {
  const actual = Number(hoy.slice(0, 4));
  const [anio, setAnio] = useState(actual + 1);
  return (
    <div className="caja">
      <h2 className="sec">Proponer los feriados de un año</h2>
      <p className="hint">Son los nacionales y el de Cochabamba, calculados. Revísalos: un decreto puede mover o agregar alguno. Desmarca los que no correspondan.</p>
      <div className="field"><label htmlFor="fer-anio">Año</label>
        <select id="fer-anio" className="input" value={anio} onChange={(e) => setAnio(Number(e.target.value))}>
          {[actual, actual + 1, actual + 2].map((a) => <option key={a} value={a}>{a}</option>)}
        </select></div>
      <FormAccion key={anio} accion={guardarFeriados} boton="Guardar los marcados" aviso>
        <fieldset className="fer-lista">
          <legend className="sr-only">Feriados de {anio}</legend>
          {feriadosDe(anio).map((f) => {
            const ya = cargados.includes(f.fecha);
            return (
              <label key={f.fecha} className="chk">
                <input type="checkbox" name="feriado" value={`${f.fecha} ${f.nombre}`} defaultChecked={!ya && f.fecha > hoy} disabled={ya} />
                <span><b className="num">{formatearFecha(f.fecha)}</b> {f.nombre}{ya && " · ya está cargado"}</span>
              </label>
            );
          })}
        </fieldset>
      </FormAccion>
    </div>
  );
}

export function AgregarFeriado() {
  return (
    <details className="acc">
      <summary>Agregar un feriado</summary>
      <FormAccion accion={guardarFeriados} boton="Guardar feriado" aviso>
        <Campo id="fer-fecha" name="fecha" type="date" etiqueta="Fecha" required />
        <Campo id="fer-nombre" name="nombre" etiqueta="Nombre" minLength={3} maxLength={80} required />
      </FormAccion>
    </details>
  );
}
