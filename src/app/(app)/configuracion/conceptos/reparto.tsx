"use client";

import { useId } from "react";
import { ErrorCampo } from "@/components/form-accion";
import { diferencia } from "@/lib/conceptos";
import { formatearBs, parsearMonto } from "@/lib/dinero";

export type FondoOpcion = { codigo: string; nombre: string };

// Cuánto suma lo escrito, en centavos. Un importe mal escrito cuenta 0 (el servidor lo rechaza con su mensaje).
export const sumaDe = (valores: Record<string, string>) => Object.values(valores).reduce((t, v) => t + (parsearMonto(v) ?? 0), 0);
export const cuadra = (valores: Record<string, string>, objetivo: number | null) =>
  Object.values(valores).filter((v) => (parsearMonto(v) ?? 0) > 0).length >= 2 && (objetivo === null ? sumaDe(valores) > 0 : sumaDe(valores) === objetivo);

// Un importe por fondo (campos rep.<código>); lo que se deja vacío no recibe nada. Muestra lo que suma y lo que falta.
export function Reparto({ fondos, valores, onCambio, objetivo }: {
  fondos: FondoOpcion[]; valores: Record<string, string>; onCambio: (codigo: string, v: string) => void; objetivo: number | null;
}) {
  const id = useId(); // dos repartos pueden estar en la misma página (precio y cuenta)
  const suma = sumaDe(valores);
  const ok = cuadra(valores, objetivo);
  return (
    <fieldset className="cfg-reparto" data-campo="reparto" tabIndex={-1}>
      <legend>Reparto entre fondos{objetivo !== null && <> · precio {formatearBs(objetivo)}</>}</legend>
      <div className="cfg-reparto-filas">
        {fondos.map((f) => (
          <div key={f.codigo} className="field">
            <label htmlFor={`${id}-${f.codigo}`}>{f.codigo} <span className="hint">{f.nombre}</span></label>
            <input id={`${id}-${f.codigo}`} name={`rep.${f.codigo}`} className="input num" inputMode="decimal" autoComplete="off" placeholder="0,00"
              value={valores[f.codigo] ?? ""} onChange={(e) => onCambio(f.codigo, e.target.value)} aria-describedby={`${id}-suma`} />
          </div>
        ))}
      </div>
      <p id={`${id}-suma`} role="status" className={`cfg-suma${ok ? " cfg-suma-ok" : ""}`}>
        {Object.values(valores).filter((v) => (parsearMonto(v) ?? 0) > 0).length < 2 ? "Pon importes en al menos dos fondos. " : ""}{diferencia(suma, objetivo)}
      </p>
      <ErrorCampo name="reparto" />
    </fieldset>
  );
}
