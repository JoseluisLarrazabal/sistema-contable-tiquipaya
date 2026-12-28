"use client";

import { useState } from "react";
import { Combobox } from "@/components/combobox";

// Un solo buscador que llena los dos parámetros del Mayor, persona y vehículo, en el formulario GET.
export function FiltroSubcuenta({ id, opciones, valor }: { id: string; opciones: { value: string; label: string }[]; valor: string }) {
  const [elegida, setElegida] = useState(valor);
  const [persona, vehiculo = ""] = elegida.split("|");
  return (
    <>
      <Combobox id={id} opciones={opciones} value={elegida} onChange={setElegida} vacio="Todas las subcuentas" />
      <input type="hidden" name="persona" value={persona} />
      <input type="hidden" name="vehiculo" value={vehiculo} />
    </>
  );
}
