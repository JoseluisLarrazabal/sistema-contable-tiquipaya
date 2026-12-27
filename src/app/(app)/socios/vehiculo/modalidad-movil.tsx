"use client";

import { useState } from "react";
import { MODALIDADES, ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { Campo } from "@/components/campo";

export function ModalidadMovil({ valorInicial, nroMovilInicial, namePrefix = "" }: { valorInicial?: string; nroMovilInicial?: string | null; namePrefix?: string }) {
  const [modalidad, setModalidad] = useState(valorInicial ?? "hoja_ruta");
  const idMod = namePrefix ? `${namePrefix}-modalidad` : "modalidad";
  const idMov = namePrefix ? `${namePrefix}-nro_movil` : "nro_movil";
  return (
    <>
      <div className="field">
        <label htmlFor={idMod}>Modalidad</label>
        <select id={idMod} name="modalidad" className="input" value={modalidad} onChange={(e) => setModalidad(e.target.value)}>
          {MODALIDADES.map((m) => <option key={m} value={m}>{ETIQUETA_MODALIDAD[m]}</option>)}
        </select>
      </div>
      {modalidad === "radio_movil" && (
        <Campo id={idMov} name="nro_movil" etiqueta="Nº de móvil (opcional)" maxLength={20} defaultValue={nroMovilInicial ?? ""} />
      )}
    </>
  );
}
