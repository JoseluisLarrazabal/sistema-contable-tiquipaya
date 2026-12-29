"use client";

import { useEffect, useRef, useState } from "react";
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

// La persona y el vehículo son de la cuenta que se estaba viendo: si al pulsar «Ver» la cuenta es otra, no viajan.
export function SoloDeSuCuenta({ cuenta }: { cuenta: string }) {
  const marca = useRef<HTMLInputElement>(null);
  useEffect(() => {
    const form = marca.current?.form;
    const quitar = (e: FormDataEvent) => {
      if (e.formData.get("cuenta") !== cuenta) { e.formData.delete("persona"); e.formData.delete("vehiculo"); }
    };
    form?.addEventListener("formdata", quitar);
    return () => form?.removeEventListener("formdata", quitar);
  }, [cuenta]);
  return <input type="hidden" ref={marca} />;
}
