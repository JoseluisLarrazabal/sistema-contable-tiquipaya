"use client";

import { useRouter } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { rutaCuentas, type Tipo } from "@/lib/obligaciones-entrada";

export function FiltroPersona({ tipo, estado }: { tipo: Tipo; estado?: string }) {
  const ir = useRouter();
  return (
    <div className="kdx-buscar">
      <CajaBusqueda etiqueta="Filtrar por persona" placeholder="Nombre, documento, código o placa" unaPorPersona alElegir={(x) => ir.push(rutaCuentas({ tipo, estado, persona: x.persona_id }))} />
    </div>
  );
}
