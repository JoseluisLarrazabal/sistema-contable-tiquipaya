"use client";

import { useEffect, useId, useState } from "react";
import { unstable_rethrow } from "next/navigation";
import { cajasDe, type CajaCobro } from "@/lib/cajas-cobro";
import { cajasDeCobro } from "./cajas";
import { usePapel } from "./contingencia/papel";

// Se relee al volver a la pantalla (Activity) y cuando cambia `releer` (tras cobrar o un rechazo). undefined: leyendo; null: no se pudo.
export function useCajas(releer: unknown): CajaCobro[] | null | undefined {
  const usuario = usePapel()?.usuario ?? null;
  const [cajas, setCajas] = useState<CajaCobro[] | null>();
  useEffect(() => {
    let vigente = true;
    cajasDeCobro(usuario)
      .then((r) => { if (vigente) setCajas(r); })
      .catch((e) => { unstable_rethrow(e); if (vigente) setCajas(null); });
    return () => { vigente = false; };
  }, [usuario, releer]);
  return cajas;
}

// En qué caja entra (o de cuál sale) el dinero. Con una sola es texto; con varias se elige. `fijo`: el envío ya salió y no se cambia.
export function EntraA({ cajas, valor, onChange, tipo = "ingresos", moneda = "BOB", etiqueta = "Entra a", fijo = false }: {
  cajas: CajaCobro[] | null | undefined; valor: string; onChange: (codigo: string) => void;
  tipo?: CajaCobro["tipo"]; moneda?: string; etiqueta?: string; fijo?: boolean;
}) {
  const id = useId();
  if (cajas === undefined) return <p className="hint">{etiqueta}: …</p>;
  if (cajas === null) return <p className="hint">{etiqueta}: tu caja habitual (no se pudo leer cuál es).</p>;
  const suyas = cajasDe(cajas, tipo, moneda);
  if (suyas.length === 0) return null; // sin caja asignada lo dice la base al cobrar
  const elegida = suyas.find((c) => c.codigo === valor) ?? suyas.find((c) => c.habitual) ?? suyas[0];
  if (suyas.length === 1) return <p className="hint">{etiqueta}: <b>{elegida.nombre}</b></p>;
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <select id={id} className="input" value={elegida.codigo} disabled={fijo} onChange={(e) => onChange(e.target.value)}>
        {suyas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}{c.habitual ? " (habitual)" : ""}</option>)}
      </select>
    </div>
  );
}
