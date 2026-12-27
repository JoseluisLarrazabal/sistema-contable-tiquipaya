"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearBs } from "@/lib/dinero";
import { actualizarDeudasHojas, reconocerDeudasHojas, type ResultadoHojas } from "../acciones";

type Fila = {
  vehiculo_id: string; codigo: string; placa: string | null; titular: string | null; baja: string | null;
  estado: "proponer" | "no_se_puede" | "reconocida"; motivo?: string | null; cantidad: number | null; precio?: number | null; importe: number | null;
  deuda?: { codigo: string; saldo: number }; cuota_pagada?: boolean; pro_pagado?: boolean; multas?: number;
  corrige?: string | null; desde?: string; hasta?: string; // corrección de una deuda anulada: su propio rango de fecha
};
export type Propuestas = { gestion: number | null; gestiones: number[]; fin?: string; fecha_sugerida?: string; hasta?: string; motivo?: string | null; filas: Fila[]; total: number };

const bs = (v: number) => formatearBs(aCentavos(Number(v)));
const TANDA = 20; // cada tanda es un viaje al servidor: el avance se ve sin esperar a la lista entera

// Lo que no entra en la deuda pero conviene saber antes de registrar.
const aparte = (f: Fila) => [
  f.cuota_pagada === false && "debe cuota sindical",
  f.pro_pagado === false && "debe Pro-Canastón",
  !!f.multas && `multas ${bs(f.multas)}`,
].filter(Boolean).join(" · ");

export function Lista({ datos, registra }: { datos: Propuestas; registra: boolean }) {
  const [sacados, setSacados] = useState(new Set<string>());
  const [fecha, setFecha] = useState(datos.fecha_sugerida ?? "");
  const [resultados, setResultados] = useState<Record<string, ResultadoHojas>>({});
  const [confirmando, setConfirmando] = useState(false);
  const [enviados, setEnviados] = useState<{ hechos: number; de: number } | null>(null);
  const [falla, setFalla] = useState("");
  const claves = useRef(new Map<string, string>()); // una clave por vehículo: repetir tras un corte no duplica
  const resumen = useRef<HTMLParagraphElement>(null);
  const enviando = enviados !== null;
  const idFecha = useId();

  const porReconocer = datos.filas.filter((f) => f.estado === "proponer" && !resultados[f.vehiculo_id]?.ok);
  const elegidas = porReconocer.filter((f) => !sacados.has(f.vehiculo_id));
  const total = elegidas.reduce((s, f) => s + aCentavos(Number(f.importe)), 0);
  // La fecha tiene que servir para todas las elegidas.
  const desde = elegidas.reduce((m, f) => (f.desde && f.desde > m ? f.desde : m), datos.fin ?? "");
  const hasta = datos.hasta ?? datos.fecha_sugerida ?? "";
  const fuera = !fecha || fecha < desde || fecha > hasta;
  const hechas = Object.values(resultados).filter((r) => r.ok).length;
  const conError = Object.values(resultados).length - hechas;

  useEffect(() => {
    if (!enviando) return;
    const f = (e: BeforeUnloadEvent) => { e.preventDefault(); e.returnValue = ""; };
    window.addEventListener("beforeunload", f);
    return () => window.removeEventListener("beforeunload", f);
  }, [enviando]);

  // Next conserva el estado al salir de la página: sin esto, una deuda anulada después seguiría saliendo «Registrada» al volver.
  useLayoutEffect(() => {
    const c = claves.current;
    return () => { setResultados({}); setSacados(new Set()); setConfirmando(false); c.clear(); };
  }, []);

  function marcar(id: string, si: boolean) {
    setConfirmando(false);
    setSacados((a) => { const n = new Set(a); if (si) n.delete(id); else n.add(id); return n; });
  }

  async function registrar() {
    const pedidos = elegidas.map((f) => {
      const clave = claves.current.get(f.vehiculo_id) ?? crypto.randomUUID();
      claves.current.set(f.vehiculo_id, clave);
      return { clave, vehiculo: f.vehiculo_id, importe: Number(f.importe) };
    });
    setConfirmando(false);
    setFalla("");
    setEnviados({ hechos: 0, de: pedidos.length });
    try {
      for (let i = 0; i < pedidos.length; i += TANDA) {
        const r = await reconocerDeudasHojas(datos.gestion!, fecha, pedidos.slice(i, i + TANDA));
        if (!r.ok) {
          setFalla(r.mensaje ?? "Tu sesión terminó o tu cuenta ya no tiene acceso.");
          break;
        }
        setResultados((a) => ({ ...a, ...Object.fromEntries(r.resultados.map((x) => [x.vehiculo, x])) }));
        setEnviados({ hechos: Math.min(i + TANDA, pedidos.length), de: pedidos.length });
      }
      await actualizarDeudasHojas();
    } catch {
      setFalla("Se cortó la conexión. Algunas deudas pueden haberse registrado: recarga la página antes de seguir.");
    }
    setEnviados(null);
    resumen.current?.focus();
  }

  return (
    <>
      <div className="recent" role="region" aria-label={`Vehículos que deben de la gestión ${datos.gestion}`} tabIndex={0}>
        <table className="tbl cta-tabla cta-mov">
          <thead>
            <tr>
              {registra && <th scope="col">
                <label className="kdx-marca"><input type="checkbox" disabled={enviando || porReconocer.length === 0} checked={porReconocer.length > 0 && elegidas.length === porReconocer.length}
                  onChange={(e) => { setConfirmando(false); setSacados(e.target.checked ? new Set() : new Set(porReconocer.map((f) => f.vehiculo_id))); }} /><span className="sr">Elegir todos</span></label>
              </th>}
              <th scope="col">Vehículo</th><th scope="col" className="col-rec">Titular</th><th scope="col" className="num col-rec">Debe</th><th scope="col" className="num">Importe</th><th scope="col">Situación</th>
            </tr>
          </thead>
          <tbody>
            {datos.filas.map((f) => {
              const r = resultados[f.vehiculo_id];
              const nombre = f.placa ? formatearPlaca(f.placa) : f.codigo;
              return (
                <tr key={f.vehiculo_id}>
                  {registra && <td>{f.estado === "proponer" && !r?.ok && (
                    <label className="kdx-marca"><input type="checkbox" disabled={enviando} checked={!sacados.has(f.vehiculo_id)} onChange={(e) => marcar(f.vehiculo_id, e.target.checked)} /><span className="sr">Registrar {nombre}</span></label>
                  )}</td>}
                  <td className="cta-mono"><Link href={`/socios/vehiculo/${f.vehiculo_id}`}>{nombre}</Link></td>
                  <td className="col-rec cta-que">{f.titular ?? "—"}{f.baja && <span className="hint">De baja desde el {formatearFecha(f.baja)}</span>}</td>
                  <td className="num col-rec">{f.cantidad === null ? "—" : f.precio != null ? `${f.cantidad} × ${bs(f.precio)}` : f.cantidad}</td>
                  <td className="num">{f.importe === null ? "—" : bs(f.importe)}</td>
                  <td className="cta-que">
                    {r?.ok ? <span className="etq etq-ok">Registrada {r.codigo}</span>
                      : r ? <span className="err"><Icono nombre="circle-alert" />{r.mensaje}</span>
                      : f.estado === "reconocida" ? <>{f.deuda!.codigo} · {Number(f.deuda!.saldo) > 0 ? `saldo ${bs(f.deuda!.saldo)}` : "saldada"}</>
                      : f.estado === "no_se_puede" ? <>No se puede: {f.motivo}</>
                      : "Por registrar"}
                    {aparte(f) && <span className="hint">Aparte: {aparte(f)}</span>}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>

      <dl className="cta-totales" aria-label="Total por registrar">
        <div>
          <dt>{registra ? "Elegidas para registrar" : "Por registrar"} · {elegidas.length} {elegidas.length === 1 ? "vehículo" : "vehículos"}</dt>
          <dd className="num">{formatearBs(total)}</dd>
        </div>
      </dl>

      {registra && (
        <div className="caja">
          <div className="lib-form">
            <div className="field"><label htmlFor={idFecha}>Fecha del asiento</label>
              <FechaTexto id={idFecha} className="input" value={fecha} min={desde} max={hasta} disabled={enviando}
                aria-describedby={elegidas.length > 0 && fuera ? `${idFecha}-r` : undefined}
                onChange={(e) => { setFecha(e.target.value); setConfirmando(false); }} />
            </div>
            <button type="button" className="btn btn-primary" disabled={enviando || confirmando || elegidas.length === 0 || fuera} onClick={() => setConfirmando(true)}>
              {enviando ? <><Icono nombre="loader-circle" className="spin" />Registrando…</> : `Registrar ${elegidas.length === 1 ? "1 deuda" : `${elegidas.length} deudas`}`}
            </button>
          </div>
          {elegidas.length > 0 && fuera && <p className="hint" id={`${idFecha}-r`}>La fecha va del {formatearFecha(desde)} al {formatearFecha(hasta)}.</p>}
          {confirmando && (
            <div className="warn" role="alert">
              <Icono nombre="triangle-alert" />
              <span>Se van a registrar {elegidas.length} {elegidas.length === 1 ? "deuda" : "deudas"} por {formatearBs(total)} con fecha {formatearFecha(fecha)}.</span>
              {/* Un Enter sostenido sobre «Registrar» no debe confirmar solo. */}
              <button type="button" className="btn btn-primary" autoFocus onKeyDown={(e) => { if (e.repeat) e.preventDefault(); }} onClick={() => void registrar()}>Sí, registrar</button>
              <button type="button" className="btn" onClick={() => setConfirmando(false)}>No</button>
            </div>
          )}
          <p ref={resumen} tabIndex={-1} role="status">
            {enviados ? `Registrando: ${enviados.hechos} de ${enviados.de}. No cierres la página.`
              : hechas + conError > 0 ? `${hechas} ${hechas === 1 ? "deuda registrada" : "deudas registradas"}${conError ? ` y ${conError} sin registrar: el motivo está en cada fila` : ""}.` : ""}
          </p>
          {falla && <p className="err" role="alert"><Icono nombre="circle-alert" />{falla}</p>}
        </div>
      )}
    </>
  );
}
