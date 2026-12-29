"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion, useCampo } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import type { VehiculoElegido } from "@/lib/tesoreria-entrada";
import { ElegirVehiculo } from "../elegir-vehiculo";
import { corregirVehiculo } from "./acciones";

function Destino({ fecha }: { fecha: string }) {
  const [v, setV] = useState<VehiculoElegido | null>(null);
  const { error, idError } = useCampo("persona");
  return (
    <div className="field">
      <ElegirVehiculo etiqueta="Vehículo correcto" correccion={fecha} elegido={v?.texto} errorId={error && !v ? idError : undefined} alElegir={setV} />
      <input type="hidden" name="vehiculo" value={v?.vehiculo_id ?? ""} />
      {v && <p className="eg-aviso" role="status"><Icono nombre="triangle-alert" /><span>El depósito quedará a nombre de <b>{v.nombre}</b>, titular el día del depósito.</span></p>}
      {!v && <ErrorCampo name="persona" />}
    </div>
  );
}

export function CorregirVehiculo({ operacion, fecha }: { operacion: string; fecha: string }) {
  return (
    <FormAccion accion={corregirVehiculo} boton="Pasar el ahorro" aviso>
      <input type="hidden" name="operacion" value={operacion} />
      <Destino fecha={fecha} />
      <Campo id="ah-motivo" name="motivo" etiqueta="Motivo" ayuda="Sin nombres: sale en el Libro Diario." required maxLength={300} />
    </FormAccion>
  );
}
