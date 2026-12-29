"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { FormAccion, useCampo, ErrorCampo } from "@/components/form-accion";
import type { VehiculoElegido } from "@/lib/tesoreria-entrada";
import { ElegirVehiculo } from "../elegir-vehiculo";
import { guardarHabitual } from "./acciones";

function Vehiculo() {
  const [v, setV] = useState<VehiculoElegido | null>(null);
  const { error, idError } = useCampo("persona");
  return (
    <div className="field">
      <ElegirVehiculo etiqueta="Vehículo" elegido={v ? `${v.texto}. Si ya tiene un monto, se cambia por el nuevo.` : undefined} errorId={error && !v ? idError : undefined} alElegir={setV} />
      <input type="hidden" name="persona" value={v?.persona_id ?? ""} />
      <input type="hidden" name="vehiculo" value={v?.vehiculo_id ?? ""} />
      {!v && <ErrorCampo name="persona" />}
    </div>
  );
}

// elegido: el vehículo de la fila en la que se pulsó «Cambiar» (o el de la ficha); sin él, se busca cualquiera.
export function PonerHabitual({ elegido }: { elegido: { persona_id: string; vehiculo_id: string; nombre: string; importe: string } | null }) {
  const id = elegido?.vehiculo_id ?? "nuevo";
  return (
    <FormAccion key={id} accion={guardarHabitual} boton="Guardar ahorro habitual" aviso>
      {elegido ? <><input type="hidden" name="persona" value={elegido.persona_id} /><input type="hidden" name="vehiculo" value={elegido.vehiculo_id} /></> : <Vehiculo />}
      <Campo key={elegido?.importe} id={`ha-importe-${id}`} name="importe" className="input num" inputMode="decimal" etiqueta="Ahorro por semana (Bs)" required
        defaultValue={elegido?.importe} ayuda="Cobrar lo propone por cada semana que se paga; ahí se puede escribir otro monto." />
    </FormAccion>
  );
}

export function QuitarHabitual({ persona, vehiculo, nombre }: { persona: string; vehiculo: string; nombre: string }) {
  return (
    <FormAccion accion={guardarHabitual} boton={<>Quitar<span className="sr-only"> el ahorro habitual de {nombre}</span></>} aviso secundario>
      <input type="hidden" name="persona" value={persona} />
      <input type="hidden" name="vehiculo" value={vehiculo} />
      <input type="hidden" name="quitar" value="si" />
    </FormAccion>
  );
}
