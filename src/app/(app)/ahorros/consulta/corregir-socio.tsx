"use client";

import { useState } from "react";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion, useCampo } from "@/components/form-accion";
import { corregirSocio } from "./acciones";

function Socio() {
  const [persona, setPersona] = useState<{ id: string; nombre: string } | null>(null);
  const { error, idError } = useCampo("persona");
  return (
    <div className="field">
      <CajaBusqueda etiqueta="Socio correcto" placeholder="Nombre, documento, código o placa" unaPorPersona errorId={error && !persona ? idError : undefined}
        alElegir={(x) => setPersona({ id: x.persona_id, nombre: `${x.nombre} · Cód. ${x.persona_codigo}` })} alEditar={() => setPersona(null)} />
      <input type="hidden" name="persona" value={persona?.id ?? ""} />
      <p className="hint" role="status">{persona?.nombre ?? "Elige al socio de la lista."}</p>
      {!persona && <ErrorCampo name="persona" />}
    </div>
  );
}

export function CorregirSocio({ operacion }: { operacion: string }) {
  return (
    <FormAccion accion={corregirSocio} boton="Pasar el ahorro" aviso>
      <input type="hidden" name="operacion" value={operacion} />
      <Socio />
      <Campo id="ah-motivo" name="motivo" etiqueta="Motivo" ayuda="Sin nombres: sale en el Libro Diario." required maxLength={300} />
    </FormAccion>
  );
}
