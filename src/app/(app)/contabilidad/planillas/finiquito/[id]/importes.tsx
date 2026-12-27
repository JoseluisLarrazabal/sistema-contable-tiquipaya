"use client";

import { useState } from "react";
import { ErrorCampo } from "@/components/form-accion";
import type { ImporteF } from "@/lib/finiquito";
import { opcionesDeuda, type Deuda } from "@/lib/planilla";

type Fila = { k: number; nombre: string; importe: string; deuda: string };
const MAXIMO = 6; // las filas del formulario

// Una lista de detalle e importe del finiquito. El servidor empareja las filas por posición: los tres campos viajan siempre.
export function Importes({ campo, que, iniciales, deudas }: { campo: "otros" | "descuentos"; que: string; iniciales: ImporteF[]; deudas: Deuda[] }) {
  const [filas, setFilas] = useState<Fila[]>(() => iniciales.map((x, k) => ({ k, nombre: x.nombre, importe: String(x.importe).replace(".", ","), deuda: x.obligacion_id ?? "" })));
  const [siguiente, setSiguiente] = useState(filas.length);
  const cambiar = (k: number, x: Partial<Fila>) => setFilas((fs) => fs.map((f) => (f.k === k ? { ...f, ...x } : f)));
  return (
    <>
      {filas.map((f, i) => (
        <div key={f.k} className="pla-nov" role="group" aria-label={`${que} ${i + 1}`}>
          <div className="field">
            <label htmlFor={`${campo}-n-${f.k}`}>Detalle</label>
            <input id={`${campo}-n-${f.k}`} name={`${campo}_nombre`} className="input" autoComplete="off" maxLength={80} value={f.nombre} onChange={(e) => cambiar(f.k, { nombre: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor={`${campo}-i-${f.k}`}>Importe Bs</label>
            <input id={`${campo}-i-${f.k}`} name={`${campo}_importe`} className="input num" inputMode="decimal" autoComplete="off" value={f.importe} onChange={(e) => cambiar(f.k, { importe: e.target.value })} />
          </div>
          {deudas.length > 0 || f.deuda ? (
            <div className="field">
              <label htmlFor={`${campo}-d-${f.k}`}>Baja una deuda</label>
              <select id={`${campo}-d-${f.k}`} name={`${campo}_deuda`} className="input" value={f.deuda} onChange={(e) => cambiar(f.k, { deuda: e.target.value })}>
                <option value="">Ninguna</option>
                {opcionesDeuda(deudas, iniciales[f.k]?.obligacion_id ?? "").map((d) => <option key={d.id} value={d.id}>{d.texto}</option>)}
              </select>
            </div>
          ) : <input type="hidden" name={`${campo}_deuda`} value="" />}
          <button type="button" className="btn" aria-label={`Quitar ${que.toLowerCase()} ${i + 1}`} onClick={() => setFilas((fs) => fs.filter((x) => x.k !== f.k))}>Quitar</button>
        </div>
      ))}
      <div className="frm-todo" data-campo={campo} tabIndex={-1}>
        {filas.length < MAXIMO && (
          <button type="button" className="enlace" onClick={() => { setFilas((fs) => [...fs, { k: siguiente, nombre: "", importe: "", deuda: "" }]); setSiguiente(siguiente + 1); }}>Agregar {que.toLowerCase()}</button>
        )}
        <ErrorCampo name={campo} />
      </div>
    </>
  );
}
