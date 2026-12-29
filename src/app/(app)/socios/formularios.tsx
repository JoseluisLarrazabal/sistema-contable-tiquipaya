"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import type { Fila } from "@/lib/buscar";

export function ElegirPersona({ nombre, etiqueta, inicial }: { nombre: string; etiqueta: string; inicial?: { id: string; texto: string } }) {
  const [persona, setPersona] = useState<{ id: string; texto: string } | null>(inicial ?? null);
  return (
    <div className="picker">
      <input type="hidden" name={nombre} value={persona?.id ?? ""} />
      <CajaBusqueda
        etiqueta={etiqueta} placeholder="Nombre, documento o código" unaPorPersona sinRotulo
        alElegir={(f: Fila) => setPersona({ id: f.persona_id, texto: `${f.nombre} (${f.persona_codigo})` })}
        alEditar={() => setPersona(null)}
      />
      <p className="hint" role="status">{persona ? <>Elegido: <b>{persona.texto}</b></> : "Ninguna persona elegida."}</p>
    </div>
  );
}

// Búsqueda de /socios: lleva a la ficha del vehículo o, si la persona no tiene, a la de la persona.
export function BuscarSocio() {
  const ir = useRouter();
  return (
    <CajaBusqueda
      etiqueta="Placa, nombre, documento o código" placeholder="Ejemplo: 4821 KTR" autoFocus sinRotulo
      alElegir={(f) => ir.push(f.vehiculo_id ? `/socios/vehiculo/${f.vehiculo_id}` : `/socios/persona/${f.persona_id}`)}
    />
  );
}
