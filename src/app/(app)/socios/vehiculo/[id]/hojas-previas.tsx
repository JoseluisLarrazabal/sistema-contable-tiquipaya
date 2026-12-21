"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import type { HojaPrevia } from "../../datos";

// Campos del formulario de hojas previas. Una exención lleva 0 hojas y el motivo obligatorio; sin exención, las hojas.
export function CamposHojasPrevias({ gestion, previa }: { gestion: number; previa?: HojaPrevia }) {
  const [exento, setExento] = useState(previa?.exento ?? false);
  return (
    <>
      <Campo id="hp-gestion" name="gestion" etiqueta="Gestión" type="number" inputMode="numeric" min={2000} max={2200} required defaultValue={gestion} />
      <label className="chk">
        <input type="checkbox" name="exento" checked={exento} onChange={(e) => setExento(e.target.checked)} />
        <span>Exento: vehículo nuevo, no compró hojas antes</span>
      </label>
      {!exento && <Campo id="hp-hojas" name="hojas" etiqueta="Hojas compradas en el sistema anterior" type="number" inputMode="numeric" min={0} max={52} required defaultValue={previa && !previa.exento ? previa.hojas : undefined} />}
      <Campo id="hp-motivo" name="motivo" maxLength={200} required={exento} etiqueta={exento ? "Motivo (obligatorio)" : "Motivo (opcional)"} defaultValue={previa?.motivo ?? undefined} />
    </>
  );
}
