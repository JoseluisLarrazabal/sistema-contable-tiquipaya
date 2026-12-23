"use client";

import { createContext, useContext, useMemo, useState } from "react";
import { Campo } from "@/components/campo";
import type { Papel } from "@/lib/contingencia";

const Contexto = createContext<Papel | null>(null);

// null: cobro normal. Con valor: las pantallas de cobro registran un recibo del talonario.
export const usePapel = () => useContext(Contexto);

export function Talonario({ fecha, usuario, children }: { fecha: string; usuario: string; children: React.ReactNode }) {
  const [numero, setNumero] = useState("");
  const papel = useMemo(() => ({ fecha, usuario, numero }), [fecha, usuario, numero]);
  return (
    <Contexto value={papel}>
      <div className="caja talonario">
        <Campo id="talonario" etiqueta="N.º del recibo del talonario" value={numero} onChange={(e) => setNumero(e.target.value)} maxLength={20} autoComplete="off" spellCheck={false} required
          ayuda="El que está impreso en el papel. Cámbialo antes de registrar cada recibo." />
      </div>
      {children}
    </Contexto>
  );
}
