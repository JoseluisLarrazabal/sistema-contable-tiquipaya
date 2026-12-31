"use client";

import { useId, useState } from "react";

// Motivo, respaldo y «Registrar el ajuste»: lo mismo en «Cierre del día» y en el arqueo recién cerrado. La acción la pone cada pantalla.
export function FormAjuste({ caja, pendiente, alRegistrar }: { caja: string; pendiente: boolean; alRegistrar: (motivo: string, respaldo: string) => void }) {
  const [motivo, setMotivo] = useState("");
  const [respaldo, setRespaldo] = useState("");
  const id = useId(); // las dos pantallas pueden quedar a la vez en el DOM (una oculta)
  return (
    <form className="frm" onSubmit={(x) => { x.preventDefault(); alRegistrar(motivo, respaldo); }}>
      <div className="field"><label htmlFor={`${id}m`}>Motivo</label>
        <input id={`${id}m`} className="input" required minLength={3} maxLength={300} value={motivo} onChange={(x) => setMotivo(x.target.value)} autoComplete="off" disabled={pendiente} /></div>
      <div className="field"><label htmlFor={`${id}r`}>Respaldo (acta, informe o nota)</label>
        <input id={`${id}r`} className="input" required maxLength={200} value={respaldo} onChange={(x) => setRespaldo(x.target.value)} autoComplete="off" disabled={pendiente} /></div>
      <div className="frm-pie"><button type="submit" className="btn btn-primary" disabled={pendiente}>Registrar el ajuste<span className="sr"> de {caja}</span></button></div>
    </form>
  );
}
