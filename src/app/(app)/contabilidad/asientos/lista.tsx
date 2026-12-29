"use client";

import { useEffect, useState } from "react";
import Form from "next/form";
import { unstable_rethrow } from "next/navigation";
import { AnularAsiento, type Asiento } from "@/components/anular-asiento";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { escribe, type Rol } from "@/lib/menu";
import { hoyIso as hoyContable, nombreMes } from "@/lib/fechas";
import { anularAsientoManual, releerAsientos } from "./acciones";
import type { AsientoLista } from "./datos";

const bs = (n: number) => (n ? formatearMonto(aCentavos(n)) : "");

export function Lista({ rol, mes, actual, inicial, version }: { rol: Rol; mes: string; actual: string; inicial: AsientoLista[] | null; version: number }) {
  const [asientos, setAsientos] = useState(inicial);
  const [alDia, setAlDia] = useState(inicial !== null); // false = la última lectura falló
  const [anular, setAnular] = useState<Asiento | null>(null);

  async function releer() {
    try {
      const r = await releerAsientos(mes);
      if (r.ok) setAsientos(r.asientos);
      setAlDia(r.ok);
    } catch (e) {
      unstable_rethrow(e);
      setAlDia(false);
    }
  }

  // Al montar, al volver a mostrarse la pantalla y después de cada registro.
  useEffect(() => {
    void releer(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [version]);

  // Los últimos 36 meses, del más nuevo al más viejo; el selector de mes del navegador sale en su idioma.
  const [a, m] = [actual, hoyContable().slice(0, 7)].sort()[1].split("-").map(Number);
  const meses = Array.from({ length: 36 }, (_, i) => new Date(Date.UTC(a, m - 1 - i, 1)).toISOString().slice(0, 7));
  if (!meses.includes(mes)) meses.push(mes);
  return (
    <section aria-labelledby="asi-lista-t" className="asi-lista">
      <h2 id="asi-lista-t" className="sec">Registrados</h2>
      <Form action="/contabilidad/asientos" scroll={false} className="lib-form" aria-label="Mes de los asientos">
        <div className="field"><label htmlFor="asi-mes">Mes</label><select key={mes} id="asi-mes" name="mes" className="input" defaultValue={mes}>
          {meses.map((x) => <option key={x} value={x}>{nombreMes(`${x}-01`)}</option>)}
        </select></div>
        <button type="submit" className="btn">Ver</button>
      </Form>
      {!alDia && <p className="err" role="alert"><Icono nombre="circle-alert" /><span>No se pudo leer la lista: puede estar desactualizada. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>}
      {asientos && asientos.length === 0 && <p className="hint">No hay asientos manuales en este mes.</p>}
      {asientos && asientos.length > 0 && (
        <div className="recent" role="region" aria-label="Asientos manuales del mes" tabIndex={0}>
          <table className="rep-tbl asi-tbl">
            <thead><tr><th scope="col">Cuenta</th><th scope="col" className="num">Debe</th><th scope="col" className="num">Haber</th></tr></thead>
            {asientos.map((a) => (
              <tbody key={a.id} className="lib-asiento">
                <tr>
                  <th scope="rowgroup" colSpan={3}>
                    <span className="nowrap">N.º {a.numero} · {formatearFecha(a.fecha)}</span> {a.extraordinario && <span className="etq etq-aviso">Extraordinario</span>} {a.glosa}
                    <span className="lib-glosa"> · Respaldo: {a.respaldo}</span>
                    {a.anulacion ? (
                      <span className="asi-anulado"><span className="tag-void">Anulado</span> con el asiento N.º {a.anulacion.numero} del {formatearFecha(a.anulacion.fecha)}. {a.anulacion.glosa}</span>
                    ) : escribe(rol) && (
                      <button type="button" className="enlace enlace-peligro" aria-label={`Anular el asiento N.º ${a.numero} del ${formatearFecha(a.fecha)}`} onClick={() => setAnular({ id: a.id, numero: a.numero, fecha: a.fecha })}>Anular</button>
                    )}
                  </th>
                </tr>
                {a.lineas.map((l, i) => (
                  <tr key={i}>
                    <td>{l.cuenta} · {l.nombre}
                      {(l.persona || l.fondo || l.tc !== null) && (
                        <span className="lib-glosa">{[l.persona, l.fondo && `Fondo ${l.fondo}`, l.tc !== null && `USD ${formatearMonto(aCentavos(l.importe_me ?? 0))} a ${l.tc}`].filter(Boolean).map((x) => ` · ${x}`)}</span>
                      )}
                    </td>
                    <td className="num">{bs(l.debe)}</td>
                    <td className="num">{bs(l.haber)}</td>
                  </tr>
                ))}
              </tbody>
            ))}
          </table>
        </div>
      )}
      <AnularAsiento asiento={anular} alCerrar={() => setAnular(null)} alAnular={() => void releer()} anular={anularAsientoManual}
        efecto="No se borra nada: se crea un asiento inverso con la fecha de hoy." />
    </section>
  );
}
