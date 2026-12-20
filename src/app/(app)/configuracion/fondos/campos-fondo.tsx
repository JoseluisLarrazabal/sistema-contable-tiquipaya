"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";

// Avisa antes de guardar si el código ya existe: guardar_centro_costo renombra ese fondo en vez de crear otro.
export function CamposFondo({ existentes, hoy }: { existentes: Record<string, string>; hoy: string }) {
  const id = useId();
  const [cod, setCod] = useState("");
  const nombre = existentes[cod];
  return (
    <>
      <Campo id={`${id}c`} name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} value={cod} onChange={(e) => setCod(e.target.value.toUpperCase().trim())}
        ayuda="Va en mayúsculas." />
      <p role="status" className="hint cfg-alerta">
        {nombre !== undefined && `Ya existe el fondo ${cod} («${nombre}»). Al guardar se cambiará su nombre; no se crea otro y su fecha de inicio no cambia.`}
      </p>
      <Campo id={`${id}n`} name="nombre" etiqueta="Nombre" required maxLength={80} />
      <Campo id={`${id}d`} name="desde" type="date" max={hoy} etiqueta="Vigente desde (opcional)"
        ayuda="Si la dejas vacía, empieza hoy. No se puede cambiar después; en un fondo que ya existe no se usa." />
    </>
  );
}
