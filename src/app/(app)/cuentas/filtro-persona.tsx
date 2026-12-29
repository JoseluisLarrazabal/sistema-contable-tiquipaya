"use client";

import { useRouter } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { rutaCuentas, type Filtros } from "@/lib/obligaciones-entrada";

export function FiltroPersona({ filtros }: { filtros: Omit<Filtros, "errores"> }) {
  const ir = useRouter();
  return (
    <div className="kdx-buscar">
      <CajaBusqueda etiqueta="Filtrar por persona" placeholder="Nombre, documento, código o placa" unaPorPersona alElegir={(x) => ir.push(rutaCuentas({ ...filtros, persona: x.persona_id }))} />
    </div>
  );
}
