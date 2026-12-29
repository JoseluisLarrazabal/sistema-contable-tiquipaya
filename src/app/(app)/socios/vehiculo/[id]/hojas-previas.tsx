"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import type { HojaPrevia } from "../../datos";

// Campos del formulario de hojas o semanas previas. Una exención lleva 0 y el motivo obligatorio; sin exención, la cantidad.
export function CamposHojasPrevias({ gestion, tope, unidad, anual, previa }: { gestion?: number; tope?: number; unidad: "hojas" | "semanas"; anual: boolean; previa?: HojaPrevia }) {
  const [exento, setExento] = useState(previa?.exento ?? false);
  return (
    <>
      <Campo id="hp-gestion" name="gestion" etiqueta="Gestión" type="number" inputMode="numeric" min={2000} max={tope} required defaultValue={gestion} />
      <label className="chk">
        <input type="checkbox" name="exento" checked={exento} onChange={(e) => setExento(e.target.checked)} />
        <span>Exento: vehículo nuevo, no {anual ? "pagó frecuencia" : unidad === "hojas" ? "compró hojas" : "pagó semanas"} antes</span>
      </label>
      {!exento && <Campo id="hp-hojas" name="hojas" etiqueta={anual ? "Gestión pagada: 52 · sin pagar: 0" : unidad === "hojas" ? "Hojas compradas en el sistema anterior" : "Semanas pagadas en el sistema anterior"} type="number" inputMode="numeric" min={0} max={52} required defaultValue={previa && !previa.exento ? previa.hojas : undefined} />}
      <Campo id="hp-motivo" name="motivo" maxLength={200} required={exento} etiqueta={exento ? "Motivo (obligatorio)" : "Motivo (opcional)"} defaultValue={previa?.motivo ?? undefined} />
    </>
  );
}
