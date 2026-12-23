"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from "react";
import { Campo } from "@/components/campo";
import type { Papel } from "@/lib/contingencia";
import { almacenDeSesion } from "@/lib/envio-pendiente";

const Contexto = createContext<Papel | null>(null);
const Fijar = createContext<(ocupado: boolean) => void>(() => {});

// null: cobro normal. Con valor: las pantallas de cobro registran un recibo del talonario.
export const usePapel = () => useContext(Contexto);

// Con un envío en curso o sin respuesta el número no se puede cambiar: el reintento tiene que salir con el del primer envío.
export function useFijarPapel(ocupado: boolean) {
  const fijar = useContext(Fijar);
  useEffect(() => fijar(ocupado), [fijar, ocupado]);
}

// llave: del número guardado mientras hay un envío sin respuesta, para que sobreviva a una recarga igual que el envío.
export function Talonario({ fecha, usuario, llave, children }: { fecha: string; usuario: string; llave: string; children: React.ReactNode }) {
  const [numero, setNumero] = useState("");
  const [fijo, setFijo] = useState(false);
  const eraFijo = useRef(false);
  const fijar = useCallback((ocupado: boolean) => setFijo(ocupado), []);
  const papel = useMemo(() => ({ fecha, usuario, numero }), [fecha, usuario, numero]);

  useEffect(() => {
    const guardado = almacenDeSesion()?.getItem(llave);
    if (guardado) setNumero(guardado); // eslint-disable-line react-hooks/set-state-in-effect -- sessionStorage solo existe en el navegador
  }, [llave]);
  useEffect(() => {
    try {
      if (fijo && numero) almacenDeSesion()?.setItem(llave, numero);
      else if (!fijo && eraFijo.current) almacenDeSesion()?.removeItem(llave);
    } catch {} // sin almacenamiento, el número solo se pierde al recargar
    eraFijo.current = fijo;
  }, [fijo, numero, llave]);

  return (
    <Contexto value={papel}>
      <Fijar value={fijar}>
        <div className="caja talonario">
          <Campo id="talonario" etiqueta="N.º del recibo del talonario" value={numero} onChange={(e) => setNumero(e.target.value)} readOnly={fijo} maxLength={20} autoComplete="off" spellCheck={false} required
            ayuda={fijo ? "No se puede cambiar mientras haya un registro en curso o sin confirmar." : "El que está impreso en el papel. Cámbialo antes de registrar cada recibo."} />
        </div>
        {children}
      </Fijar>
    </Contexto>
  );
}
