"use client";

import { useState } from "react";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { Campo } from "@/components/campo";
import { FormAccion, useCampo, ErrorCampo } from "@/components/form-accion";
import { guardarHabitual } from "./acciones";

function Socio() {
  const [persona, setPersona] = useState<{ id: string; nombre: string } | null>(null);
  const { error, idError } = useCampo("persona");
  return (
    <div className="field">
      <CajaBusqueda etiqueta="Socio" placeholder="Placa, nombre, documento o código" unaPorPersona errorId={error && !persona ? idError : undefined}
        alElegir={(x) => setPersona({ id: x.persona_id, nombre: `${x.nombre} · Cód. ${x.persona_codigo}` })} alEditar={() => setPersona(null)} />
      <input type="hidden" name="persona" value={persona?.id ?? ""} />
      <p className="hint" role="status">{persona?.nombre ?? "Elige al socio de la lista. Si ya tiene un monto, se cambia por el nuevo."}</p>
      {!persona && <ErrorCampo name="persona" />}
    </div>
  );
}

// elegido: el socio de la fila en la que se pulsó «Cambiar»; sin él, se busca a cualquiera.
export function PonerHabitual({ elegido }: { elegido: { persona_id: string; nombre: string; importe: string } | null }) {
  return (
    <FormAccion key={elegido?.persona_id ?? "nuevo"} accion={guardarHabitual} boton="Guardar ahorro habitual" aviso>
      {elegido ? <input type="hidden" name="persona" value={elegido.persona_id} /> : <Socio />}
      <Campo key={elegido?.importe} id="ha-importe" name="importe" className="input num" inputMode="decimal" etiqueta="Ahorro por semana (Bs)" required
        defaultValue={elegido?.importe} ayuda="Cobrar lo propone por cada semana que se paga; ahí se puede escribir otro monto." />
    </FormAccion>
  );
}

export function QuitarHabitual({ persona, nombre }: { persona: string; nombre: string }) {
  return (
    <FormAccion accion={guardarHabitual} boton={<>Quitar<span className="sr-only"> el ahorro habitual de {nombre}</span></>} aviso secundario>
      <input type="hidden" name="persona" value={persona} />
      <input type="hidden" name="quitar" value="si" />
    </FormAccion>
  );
}
