"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";

export type SerieElegible = { nombre: string; proximo: number | null }; // proximo: el N.º que saldría hoy; null si la serie aún no se configuró

// El número que sigue se muestra mientras se escribe; la casilla solo aparece cuando los dos números coinciden y hay serie elegida.
// El aviso va en una región de estado propia: la casilla queda fuera, para que el lector de pantalla no la lea como mensaje.
export function CamposSerie({ series, anio }: { series: Record<string, SerieElegible>; anio: string }) {
  const [serie, setSerie] = useState("");
  const [a, setA] = useState("");
  const [b, setB] = useState("");
  const id = useId();
  const solo = (v: string) => /^\d{1,8}$/.test(v);
  const valido = solo(a) && a === b;
  const siguiente = valido ? String(Number(a) + 1) : null;
  const ahora = serie ? series[serie]?.proximo : undefined;
  const aviso = (a && !solo(a)) || (b && !solo(b)) ? "Solo cifras, sin puntos." : !siguiente ? "Escribe el número dos veces igual para confirmar." : "";
  return (
    <>
      <div className="field">
        <label htmlFor={`${id}s`}>Serie</label>
        <select id={`${id}s`} name="serie" className="input" required value={serie} onChange={(e) => setSerie(e.target.value)}>
          <option value="" disabled>Elige…</option>
          {Object.entries(series).map(([c, s]) => <option key={c} value={c}>{c} · {s.nombre}</option>)}
        </select>
      </div>
      <Campo id={`${id}a`} name="ultimo" etiqueta={`Último número ya emitido en ${anio}`} inputMode="numeric" required maxLength={8} value={a} onChange={(e) => setA(e.target.value)}
        ayuda={`El del último recibo de ${anio} en el sistema anterior. Si en ${anio} no emitió ninguno, escribe 0.`} />
      <Campo id={`${id}b`} name="ultimo2" etiqueta="Escríbelo otra vez" inputMode="numeric" required maxLength={8} value={b} onChange={(e) => setB(e.target.value)} />
      <p role="status" className="hint">{aviso}</p>
      <input type="hidden" name="anio" value={anio} />
      {siguiente && serie && (
        <div className="field cfg-confirma">
          <label key={`${serie}-${siguiente}`}>
            <input type="checkbox" name="confirmo" value="si" required />
            <span>Confirmo: el primer recibo de {serie} en {anio} será el N.º <b>{siguiente}</b>{" "}
              (ahora: {ahora === null || ahora === undefined ? "sin configurar" : ahora})</span>
          </label>
        </div>
      )}
    </>
  );
}
