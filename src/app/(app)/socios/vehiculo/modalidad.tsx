"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { Fecha, SelectLinea, type Linea } from "../campos";
import { ETIQUETA_MODALIDAD, maxDesdeDerecho, minDesdeDerecho, MODALIDADES } from "@/lib/socios-entrada";

// Modalidad, número de móvil (solo radio móvil, ID-05) y herramienta. `pre` distingue los ids cuando el formulario edita.
// `alta` (hoy y las categorías, solo al registrar) pone la categoría y la fecha de entrada: lo que piden depende de la modalidad.
export function CamposModalidad({ pre = "", modalidad, nroMovil, doble, alta }: { pre?: string; modalidad?: string; nroMovil?: string | null; doble?: boolean; alta?: { hoy: string; lineas: Linea[] } }) {
  const [elegida, setElegida] = useState(modalidad ?? "hoja_ruta");
  const [derecho, setDerecho] = useState(false);
  const [linea, setLinea] = useState("");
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
      {alta && (
        <>
          <SelectLinea id={`${pre}linea`} lineas={alta.lineas} etiqueta={elegida === "hoja_ruta" ? "Categoría" : "Categoría (opcional)"} vacio={elegida === "hoja_ruta" ? "Elige la categoría" : "Sin categoría"} alElegir={setLinea} />
          {linea && <label className="chk">
            <input type="checkbox" name="afiliar" defaultChecked />
            <span>Afiliar al titular a esta categoría</span>
          </label>}
        </>
      )}
      {alta && elegida === "hoja_ruta" && (
        <>
          <label className="chk">
            <input type="checkbox" name="derecho" checked={derecho} onChange={(e) => setDerecho(e.target.checked)} />
            <span>Derecho al trabajo: paga cada semana a Bolsa Común en lugar de comprar hoja de ruta</span>
          </label>
          {derecho && <CamposDerecho pre={pre} name="derecho_desde" motivo="derecho_motivo" />}
          {!derecho && <Campo id={`${pre}ahorro`} name="ahorro" className="input num" inputMode="decimal" etiqueta="Ahorro habitual por semana (Bs), opcional" ayuda="Cobrar lo propone al vender sus hojas." />}
        </>
      )}
      {alta && <Fecha id="desde" hoy={alta.hoy} etiqueta="Vigente desde"
        ayuda={`Fecha en que entró al sindicato.${elegida === "hoja_ruta" ? " Si entró después del 1 de julio, cumple con 27 hojas." : ""} Vacía: hoy.`} />}
    </>
  );
}

// Desde qué semana rige (cuenta entera, desde su lunes) y el papel que lo respalda.
export function CamposDerecho({ pre = "", name = "desde", motivo = "motivo" }: { pre?: string; name?: string; motivo?: string }) {
  return (
    <>
      <Campo id={`${pre}derecho-desde`} name={name} type="date" min={minDesdeDerecho()} max={maxDesdeDerecho()} etiqueta="Rige desde" ayuda="Cuenta la semana entera. Vacía: la semana en curso." />
      <Campo id={`${pre}derecho-motivo`} name={motivo} etiqueta="Carta o solicitud (obligatorio)" required maxLength={200} />
    </>
  );
}
