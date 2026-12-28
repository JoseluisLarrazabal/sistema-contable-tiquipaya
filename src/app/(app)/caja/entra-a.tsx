"use client";

import { useId, useState } from "react";
import { cajasDe, nombreEnviado, type CajaCobro } from "@/lib/cajas-cobro";

// La última lista buena: si una relectura falla (null) se conserva, y la caja elegida sigue viajando; la base la valida.
// null: la primera lectura falló. undefined: todavía no se leyó.
export function useCajas(leidas: CajaCobro[] | null | undefined): CajaCobro[] | null | undefined {
  const [buenas, setBuenas] = useState(leidas ?? null);
  if (leidas && leidas !== buenas) setBuenas(leidas);
  return leidas ?? buenas ?? leidas;
}

// En qué caja entra (o de cuál sale) el dinero. Con una sola es texto; con varias se elige. `fijo`: el envío ya salió y `valor` es lo enviado.
export function EntraA({ cajas, valor, onChange, tipo = "ingresos", moneda = "BOB", etiqueta = "Entra a", fijo = false, todos = false }: {
  cajas: CajaCobro[] | null | undefined; valor: string; onChange: (codigo: string) => void;
  tipo?: CajaCobro["tipo"]; moneda?: string; etiqueta?: string; fijo?: boolean; todos?: boolean;
}) {
  const id = useId();
  if (fijo) {
    const nombre = nombreEnviado(cajas, valor);
    return <p className="hint">{etiqueta}: {nombre ? <b>{nombre}</b> : "tu caja habitual"}</p>;
  }
  if (cajas === undefined) return <p className="hint">{etiqueta}: …</p>;
  if (cajas === null) return <p className="hint">{etiqueta}: tu caja habitual (no se pudo leer cuál es).</p>;
  const suyas = todos ? (cajas ?? []).filter((c) => c.moneda === moneda) : cajasDe(cajas, tipo, moneda);
  if (suyas.length === 0) return null; // sin caja asignada lo dice la base al cobrar
  const elegida = suyas.find((c) => c.codigo === valor) ?? suyas.find((c) => c.habitual) ?? suyas[0];
  if (suyas.length === 1) return <p className="hint">{etiqueta}: <b>{elegida.nombre}</b></p>;
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <select id={id} className="input" value={elegida.codigo} onChange={(e) => onChange(e.target.value)}>
        {suyas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}{c.habitual ? " (habitual)" : ""}</option>)}
      </select>
    </div>
  );
}
