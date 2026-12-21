"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { rutaVehiculo } from "@/lib/kardex";

// Un socio con dos vehículos sale en dos filas: cada kardex es de un vehículo, nunca se suman.
export function Buscador({ autoFocus }: { autoFocus: boolean }) {
  const ir = useRouter();
  const [aviso, setAviso] = useState("");
  return (
    <div className="kdx-buscar">
      <CajaBusqueda etiqueta="Buscar por placa o socio" placeholder="Placa, nombre, documento o código" autoFocus={autoFocus}
        alEditar={() => setAviso("")}
        alElegir={(f) => (f.vehiculo_id ? ir.push(rutaVehiculo(f.vehiculo_id)) : setAviso(`${f.nombre} no tiene ningún vehículo registrado.`))} />
      <p className="hint" role="status">{aviso}</p>
    </div>
  );
}
