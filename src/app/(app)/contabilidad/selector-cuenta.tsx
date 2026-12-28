"use client";

import { useState } from "react";
import { Combobox, type Opcion } from "@/components/combobox";
import { formatearFecha } from "@/lib/buscar";
import type { Opciones } from "@/lib/libros";

export function SelectorCuentaCombo({
  id,
  opciones,
  valor,
  obligatoria,
  conSub = false,
  name = "cuenta",
}: {
  id: string;
  opciones: Opciones;
  valor?: string;
  obligatoria: boolean;
  conSub?: boolean;
  name?: string;
}) {
  const planes = opciones.planes
    .map((p) => (conSub ? { ...p, cuentas: p.cuentas.filter((c) => c.auxiliar) } : p))
    .filter((p) => p.cuentas.length > 0);
  const combo: Opcion[] = planes.flatMap((p) =>
    p.cuentas.map((c) => ({
      value: c.id,
      label: `${c.codigo} · ${c.nombre}${c.activa ? "" : " (inactiva)"}${planes.length > 1 ? ` · Plan ${p.codigo}` : ""}`,
    })),
  );
  const [sel, setSel] = useState(valor ?? "");
  return (
    <Combobox
      id={id}
      vacio={obligatoria ? "Busca la cuenta" : "Todas las cuentas"}
      opciones={combo}
      value={sel}
      onChange={setSel}
      placeholder={obligatoria ? "Busca la cuenta" : "Todas las cuentas"}
      name={name}
    />
  );
}
