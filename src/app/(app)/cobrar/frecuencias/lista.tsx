"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { Icono } from "@/components/icono";
import { formatearPlaca } from "@/lib/buscar";
import { filtrarPendientes, totalDebe } from "@/lib/frecuencias";
import { frecuenciasPendientes, type Pendiente } from "../acciones";

type Carga = "cargando" | "ok" | "servicio" | "sesion" | "permiso";

// Radiomóviles y camionetas con semanas sin pagar de la gestión en curso. Solo informa: un clic lleva a /cobrar con ese vehículo ya elegido (ni el delegado ni fiscalización cobran frecuencias).
export function Lista({ puedeCobrar }: { puedeCobrar: boolean }) {
  const [filas, setFilas] = useState<Pendiente[]>([]);
  const [carga, setCarga] = useState<Carga>("cargando");
  const [texto, setTexto] = useState("");
  const ir = useRouter();

  async function leer() {
    setCarga("cargando");
    try {
      const r = await frecuenciasPendientes();
      if (r.ok) setFilas(r.filas);
      setCarga(r.ok ? "ok" : r.motivo);
    } catch {
      setCarga("servicio");
    }
  }

  // Con Activity la página sigue montada al volver: se relee cada vez que se muestra (un cobro pudo cambiar la lista).
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void leer();
  }, []);

  // Toda la fila lleva a cobrar, salvo un clic que ya es de un enlace (lo navega él) o con modificador (nueva pestaña, selección): ahí no se hace nada más.
  function alClicFila(e: React.MouseEvent, href: string) {
    if (e.button !== 0 || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey || (e.target as HTMLElement).closest("a, button")) return;
    ir.push(href);
  }

  const vistas = filtrarPendientes(filas, texto);
  const f0 = filas[0];
  return (
    <>
      <p className="hint">{f0 ? `Semana ${f0.semana} de ${f0.gestion}. «Debe» cuenta las semanas sin pagar de la gestión, esta incluida.` : "Semanas sin pagar de la gestión en curso, la actual incluida."}</p>
      <div className="field fr-buscar">
        <label htmlFor="fr-q">Buscar por placa, código o titular</label>
        <input id="fr-q" name="q" className="input" type="search" autoComplete="off" spellCheck={false} value={texto} onChange={(e) => setTexto(e.target.value)} />
      </div>
      <div aria-live="polite" role="status" className="hint">
        {carga === "ok" ? `${vistas.length} de ${filas.length} vehículos · ${totalDebe(vistas)} semanas sin pagar` : ""}
      </div>
      <div className="recent" role="region" aria-label="Frecuencias pendientes" tabIndex={0} aria-busy={carga === "cargando"}>
        <table className="tbl">
          <thead><tr><th scope="col">Placa</th><th scope="col" className="c-opc">Código</th><th scope="col">Titular</th><th scope="col" className="num c-opc">Semana</th><th scope="col" className="num">Debe</th>{puedeCobrar && <th scope="col"><span className="sr-only">Cobrar</span></th>}</tr></thead>
          <tbody>
            {carga === "cargando" ? <tr><td colSpan={6} className="vacio"><Icono nombre="loader-circle" className="spin" /> Cargando…</td></tr>
              : carga === "servicio" ? <tr><td colSpan={6} className="vacio" role="alert">No se pudo leer la lista. <button type="button" className="enlace" onClick={() => void leer()}>Reintentar</button></td></tr>
              : carga === "permiso" ? <tr><td colSpan={6} className="vacio" role="alert">No tienes permiso para ver esta lista.</td></tr>
              : carga === "sesion" ? <tr><td colSpan={6} className="vacio" role="alert">Tu sesión terminó o tu cuenta ya no tiene acceso.</td></tr>
              : vistas.length === 0 ? <tr><td colSpan={6} className="vacio">{filas.length === 0 ? "No hay frecuencias pendientes esta semana." : "Ningún vehículo coincide con la búsqueda."}</td></tr>
              : vistas.map((r) => {
                const placa = r.placa ? formatearPlaca(r.placa) : "Sin placa";
                // La búsqueda no conoce el código del vehículo: sin placa se busca por el nombre del titular.
                const href = `/cobrar?${new URLSearchParams({ v: r.vehiculo_id, q: r.placa ?? r.titular ?? "" })}`;
                return (
                  <tr key={r.vehiculo_id} onClick={puedeCobrar ? (e) => alClicFila(e, href) : undefined}>
                    <td className="l"><b>{placa}</b></td>
                    <td className="l c-opc">{r.codigo}</td>
                    <td className="cut" title={r.titular ?? undefined}>{r.titular ?? "—"}</td>
                    <td className="num c-opc">{r.semana}/{r.gestion}</td>
                    <td className="num">{r.debe}</td>
                    {puedeCobrar && <td><Link className="enlace" href={href} aria-label={`Cobrar a ${placa}`}>Cobrar</Link></td>}
                  </tr>
                );
              })}
          </tbody>
        </table>
      </div>
    </>
  );
}
