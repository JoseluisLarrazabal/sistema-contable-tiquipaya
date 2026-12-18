"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";

// El número que sigue se muestra mientras se escribe; la casilla de confirmación solo aparece cuando los dos números coinciden.
export function CamposSerie({ series }: { series: Record<string, string> }) {
  const [a, setA] = useState("");
  const [b, setB] = useState("");
  const id = useId();
  const valido = /^\d{1,8}$/.test(a) && a === b;
  const siguiente = valido ? String(Number(a) + 1) : null;
  return (
    <>
      <div className="field">
        <label htmlFor={`${id}s`}>Serie</label>
        <select id={`${id}s`} name="serie" className="input" required defaultValue="">
          <option value="" disabled>Elige…</option>
          {Object.entries(series).map(([c, n]) => <option key={c} value={c}>{c} · {n}</option>)}
        </select>
      </div>
      <Campo id={`${id}a`} name="ultimo" etiqueta="Último número ya emitido" inputMode="numeric" required maxLength={8} value={a} onChange={(e) => setA(e.target.value)}
        ayuda="El del último recibo del sistema anterior. Si es una serie nueva, escribe 0." />
      <Campo id={`${id}b`} name="ultimo2" etiqueta="Escríbelo otra vez" inputMode="numeric" required maxLength={8} value={b} onChange={(e) => setB(e.target.value)} />
      <div className="field cfg-confirma" role="status">
        {siguiente
          ? <label><input type="checkbox" name="confirmo" value="si" required /> Confirmo: el primer recibo será el N.º <b>{siguiente}</b></label>
          : <span className="hint">Escribe el número dos veces igual para confirmar.</span>}
      </div>
    </>
  );
}
