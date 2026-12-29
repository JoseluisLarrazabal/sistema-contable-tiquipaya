"use client";

import { useState, type Ref } from "react";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { vehiculoElegido, type VehiculoElegido } from "@/lib/tesoreria-entrada";

// El buscador de siempre, donde solo se puede elegir la fila de un vehículo que ahorra. elegido: lo que se muestra bajo el campo.
export function ElegirVehiculo({ etiqueta = "Vehículo que ahorra", elegido, errorId, ocupado, ref, alElegir }: {
  etiqueta?: string; elegido?: string; errorId?: string; ocupado?: boolean; ref?: Ref<ControlBusqueda>; alElegir: (v: VehiculoElegido | null) => void;
}) {
  const [no, setNo] = useState(false);
  return (
    <>
      <CajaBusqueda ref={ref} etiqueta={etiqueta} placeholder="Placa, nombre, documento o código" ocupado={ocupado} errorId={errorId}
        alElegir={(x) => { const v = vehiculoElegido(x); setNo(!v); alElegir(v); }}
        alEditar={() => { setNo(false); alElegir(null); }} />
      <p className={no ? "err" : "hint"} role="status">{no ? "Ahí no se ahorra: elige la fila de un vehículo de hoja de ruta en servicio." : elegido ?? "Elige el vehículo de la lista."}</p>
    </>
  );
}
