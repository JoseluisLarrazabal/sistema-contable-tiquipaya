"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { Fecha } from "../campos";
import { ETIQUETA_MODALIDAD, MODALIDADES } from "@/lib/socios-entrada";

// Modalidad, número de móvil (solo radio móvil, ID-05) y herramienta. `pre` distingue los ids cuando el formulario edita.
// `alta` (hoy, solo al registrar) pone la fecha de entrada, después de `children`: su ayuda depende de la modalidad.
export function CamposModalidad({ pre = "", modalidad, nroMovil, doble, alta, children }: { pre?: string; modalidad?: string; nroMovil?: string | null; doble?: boolean; alta?: string; children?: React.ReactNode }) {
  const [elegida, setElegida] = useState(modalidad ?? "hoja_ruta");
  return (
    <>
      <div className="field">
        <label htmlFor={`${pre}modalidad`}>Modalidad</label>
        <select id={`${pre}modalidad`} name="modalidad" className="input" value={elegida} onChange={(e) => setElegida(e.target.value)}>
          {MODALIDADES.map((m) => <option key={m} value={m}>{ETIQUETA_MODALIDAD[m]}</option>)}
        </select>
      </div>
      {elegida === "radio_movil" && <Campo id={`${pre}nro_movil`} name="nro_movil" etiqueta="Número de móvil (opcional)" autoCapitalize="characters" pattern="00|([Ss][ \-]*)?[1-9][0-9]*" maxLength={8} ayuda="Números sin ceros delante; también 00, o S y el número (S11)." defaultValue={nroMovil ?? ""} />}
      <div className="field">
        <label htmlFor={`${pre}es_doble`}>Herramienta</label>
        <select id={`${pre}es_doble`} name="es_doble" className="input" defaultValue={doble ? "true" : "false"}>
          <option value="false">Titular (dueño del vehículo)</option>
          <option value="true">Doble (chofer)</option>
        </select>
      </div>
      {children}
      {alta && <Fecha id="desde" hoy={alta} etiqueta="Vigente desde"
        ayuda={`Fecha en que entró al sindicato.${elegida === "hoja_ruta" ? " Si entró después del 1 de julio, cumple con 27 hojas." : ""} Vacía: hoy.`} />}
    </>
  );
}
