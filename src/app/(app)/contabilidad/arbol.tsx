"use client";

import { Fragment, useState, type CSSProperties, type ReactNode } from "react";
import { Icono } from "@/components/icono";

export type FilaSumas = { id: string; padres: string[]; rama: boolean; nivel: number; clase: string; plan?: string; codigo: ReactNode; nombre: string; extra?: ReactNode; cifras: ReactNode };

// Las filas llegan hechas del servidor: aquí solo se contraen y expanden. Las contraídas siguen en la página, así que el papel las lleva todas (globals.css).
export function ArbolSumas({ filas, cabeza, pie }: { filas: FilaSumas[]; cabeza: ReactNode; pie: ReactNode }) {
  const [cerradas, setCerradas] = useState<ReadonlySet<string>>(new Set());
  const alternar = (id: string) => setCerradas((antes) => {
    const s = new Set(antes);
    if (!s.delete(id)) s.add(id);
    return s;
  });
  return (
    <>
      {filas.some((f) => f.rama) && (
        <div className="lib-pantalla lib-plegar">
          <button type="button" className="btn" onClick={() => setCerradas(new Set())}>Expandir todo</button>
          <button type="button" className="btn" onClick={() => setCerradas(new Set(filas.filter((f) => f.rama).map((f) => f.id)))}>Contraer todo</button>
        </div>
      )}
      <div className="lib-marco" role="region" tabIndex={0} aria-label="Cuentas del Balance de Comprobación">
        <table className="rep-tbl lib-sumas">
          <caption className="sr">Saldo anterior, sumas del periodo y saldo final de cada cuenta, por nivel del plan de cuentas</caption>
          {cabeza}
          <tbody>
            {filas.map((f) => (
              <Fragment key={f.id}>
                {f.plan && <tr className="rep-grupo"><th scope="colgroup" colSpan={8}>Plan de cuentas {f.plan}</th></tr>}
                <tr className={f.padres.some((p) => cerradas.has(p)) ? `${f.clase} lib-plegada` : f.clase}>
                  <td className="mono">{f.codigo}</td>
                  <th scope="row" className="lib-nombre" style={{ "--sangria": f.nivel - 1 } as CSSProperties}>
                    {f.rama
                      ? <button type="button" className="lib-rama" aria-expanded={!cerradas.has(f.id)} onClick={() => alternar(f.id)}><Icono nombre="chevron-down" /><span>{f.nombre}</span></button>
                      : <span className="lib-suelta">{f.nombre}</span>}
                    {f.extra}
                  </th>
                  {f.cifras}
                </tr>
              </Fragment>
            ))}
          </tbody>
          {pie}
        </table>
      </div>
    </>
  );
}
