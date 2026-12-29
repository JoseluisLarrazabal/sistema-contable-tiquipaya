"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion, useCampo } from "@/components/form-accion";
import type { VehiculoElegido } from "@/lib/tesoreria-entrada";
import { ElegirVehiculo } from "../elegir-vehiculo";
import { corregirVehiculo } from "./acciones";

function Destino() {
  const [v, setV] = useState<VehiculoElegido | null>(null);
  const { error, idError } = useCampo("persona");
  return (
    <div className="field">
      <ElegirVehiculo etiqueta="Vehículo correcto" elegido={v?.texto} errorId={error && !v ? idError : undefined} alElegir={setV} />
      <input type="hidden" name="persona" value={v?.persona_id ?? ""} />
      <input type="hidden" name="vehiculo" value={v?.vehiculo_id ?? ""} />
      {!v && <ErrorCampo name="persona" />}
    </div>
  );
}

export function CorregirVehiculo({ operacion }: { operacion: string }) {
  return (
    <FormAccion accion={corregirVehiculo} boton="Pasar el ahorro" aviso>
      <input type="hidden" name="operacion" value={operacion} />
      <Destino />
      <Campo id="ah-motivo" name="motivo" etiqueta="Motivo" ayuda="Sin nombres: sale en el Libro Diario." required maxLength={300} />
    </FormAccion>
  );
}
