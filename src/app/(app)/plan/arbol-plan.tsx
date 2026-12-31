"use client";

import { Fragment, useId, useState, type CSSProperties } from "react";
import { BotonImprimir } from "@/components/boton-imprimir";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { alternarPlegado, armarArbol, conPuntos, filasVisibles, NIVELES_PLAN, panelPuesto, resta, type Abierta, type FilaArbol, type NodoPlan } from "@/lib/plan-arbol";
import { dinero } from "@/lib/reportes";
import { Cambios, FormAgregar } from "./cuentas";
import { useCambiosAbiertos } from "./llave";
import { PersonasCuenta } from "./personas";
import type { DatosUso } from "./uso";

// `n` viene en el sentido de la cuenta. Si la cuenta resta en su grupo, su saldo normal se ve con signo menos.
export const Saldo = ({ n, resta: menos }: { n: number; resta?: boolean }) =>
  n === 0 ? <span className="lib-nada">—</span> : <>{menos && n > 0 && "−"}{dinero(Math.abs(n))}{n < 0 && <span className="lib-contrario" title="Saldo contrario a la naturaleza de la cuenta"> contr.</span>}</>;

// Arriba y al pie del panel de cambios, que es alto.
const CerrarPanel = ({ cuenta, onClick }: { cuenta: NodoPlan; onClick: () => void }) =>
  <button type="button" className="btn plan-cerrar" aria-label={`Cerrar los cambios de ${conPuntos(cuenta.codigo)} ${cuenta.nombre}`} onClick={onClick}>Cerrar</button>;

// Arranca plegado en los subgrupos. Las filas plegadas siguen en la página, así que el papel las lleva todas (globals.css).
// En un borrador (`borrador`) no hay saldos, personas ni papel: es el plan que se está armando, con las apagadas a la vista.
export function ArbolPlan({ plan, cuentas, avisos = [], hoy, cambia: puede, org, emision, borrador = false, usos }: {
  plan: { id: string; codigo: string; nombre: string }; cuentas: NodoPlan[]; avisos?: string[]; hoy: string; cambia: boolean; org?: string; emision?: string; borrador?: boolean; usos?: DatosUso;
}) {
  const id = useId();
  const cambia = useCambiosAbiertos() && puede;
  const [altaAbierta] = useState(borrador && cuentas.length === 0); // un borrador vacío arranca con el alta abierta, y no se cierra al guardar la primera
  const todas = armarArbol(cuentas);
  const subgrupos = () => new Set(todas.filter((f) => f.rama && f.nivel === 3).map((f) => f.id));
  const [texto, setTexto] = useState("");
  const [apagadas, setApagadas] = useState(borrador);
  const [cerradas, setCerradas] = useState<ReadonlySet<string>>(subgrupos);
  const [abierta, setAbierta] = useState<Abierta | null>(); // sin elegir: manda lo buscado; null: cerrada a propósito
  const buscando = texto.trim() !== "";
  const vista = filasVisibles(todas, texto, apagadas);
  // El código de una persona abre su cuenta con ella ya buscada.
  const delCodigo = vista.persona ? vista.filas.find((f) => f.personas) : undefined;
  const ver: Abierta | null = abierta !== undefined ? abierta : delCodigo ? { id: delCodigo.id, que: "personas" } : null;
  if (panelPuesto(abierta, cambia) !== abierta) setAbierta(null); // «Cerrar ahora»
  const alternar = (x: string) => {
    const tapada = ver?.id === x && ver.que === "cambiar";
    if (tapada) setAbierta(null);
    setCerradas((antes) => alternarPlegado(antes, x, tapada));
  };
  // El foco vuelve al «Cambiar» de la fila: el botón que se pulsó desaparece con el panel.
  const cerrarPanel = (x: string) => {
    document.getElementById(`${id}c${x}`)?.focus();
    setAbierta(null);
  };
  const abrir = (f: FilaArbol, que: Abierta["que"]) => setAbierta(ver?.id === f.id && ver.que === que ? null : { id: f.id, que });
  const aviso = buscando
    ? `${vista.halladas} ${vista.halladas === 1 ? "cuenta" : "cuentas"}.${vista.ocultas ? ` Hay ${vista.ocultas} ${vista.ocultas === 1 ? "apagada" : "apagadas"} sin mostrar.` : ""}`
    : "";
  return (
    <>
      <div className="rep-ui">
        {cambia && (
          <details className="acc plan-alta" open={altaAbierta || undefined}>
            <summary>Agregar una cuenta</summary>
            <FormAgregar plan={plan.id} cuentas={cuentas} raiz={borrador} usos={usos} />
          </details>
        )}
        <div className="lib-form">
          <div className="field lib-cuenta">
            <label htmlFor={`${id}b`}>Buscar por código o nombre</label>
            <input id={`${id}b`} type="search" className="input" autoComplete="off" spellCheck={false} maxLength={80} value={texto} placeholder="1.1.1.01 o Caja…"
              onChange={(e) => { setTexto(e.target.value); setAbierta(undefined); }} />
          </div>
          <label className="lib-check"><input type="checkbox" checked={apagadas} onChange={(e) => setApagadas(e.target.checked)} />Ver las cuentas apagadas</label>
        </div>
        <p className="hint" role="status">{aviso}</p>
        <div className="lib-barra">
          <div className="lib-plegar">
            <button type="button" className="btn" disabled={buscando} onClick={() => setCerradas(new Set())}>Expandir todo</button>
            <button type="button" className="btn" disabled={buscando} onClick={() => setCerradas(new Set(todas.filter((f) => f.rama).map((f) => f.id)))}>Contraer todo</button>
          </div>
          {!borrador && (
            <div className="rep-acciones">
              <BotonImprimir />
              <a className="btn" href={`/plan/excel${apagadas ? "?apagadas=1" : ""}`} download><Icono nombre="download" />Descargar Excel</a>
            </div>
          )}
        </div>
      </div>
      <article className="rep-hoja rep-v lib-hoja plan-hoja" aria-label={borrador ? `Cuentas del borrador ${plan.codigo}` : "Plan de cuentas vigente"}>
        {!borrador && (
          <header className="rep-cab lib-papel">
            <p className="rep-org lib-may">{org}</p>
            <h2 className="rep-titulo">PLAN DE CUENTAS</h2>
            <p className="rep-periodo">{plan.nombre} ({plan.codigo}) · saldos al {formatearFecha(hoy)} · expresado en bolivianos</p>
            {buscando && <p className="rep-periodo">Solo lo que coincide con «{texto.trim()}»</p>}
          </header>
        )}
        {avisos.map((a) => <p key={a} className="warn"><Icono nombre="circle-alert" /><span>{a}</span></p>)}
        {vista.filas.length === 0 ? <p className="rep-vacio">{cuentas.length === 0 ? "Todavía no tiene cuentas. Empieza por las clases: Activo, Pasivo, Patrimonio, Ingresos y Gastos." : "Ninguna cuenta coincide con la búsqueda."}</p> : (
          <div className="lib-marco" role="region" tabIndex={0} aria-label="Cuentas del plan">
            <table className="rep-tbl plan-tbl">
              <caption className="sr">{borrador ? `Cuentas del borrador ${plan.codigo} por nivel` : `Cuentas del plan vigente por nivel, con su saldo al ${formatearFecha(hoy)}`}</caption>
              <thead><tr><th scope="col">Código</th><th scope="col">Cuenta</th>{!borrador && <th scope="col" className="num">Saldo (Bs)</th>}</tr></thead>
              <tbody>
                {vista.filas.map((f) => {
                  const plegada = !buscando && f.padres.some((p) => cerradas.has(p)) ? " lib-plegada" : "";
                  const que = ver?.id === f.id ? ver.que : null;
                  const datos = [NIVELES_PLAN[f.nivel - 1], f.moneda === "USD" && "en dólares", f.personas && "con personas", f.usos && `se usa en ${f.usos}`].filter(Boolean).join(" · ");
                  return (
                    <Fragment key={f.id}>
                      <tr className={`lib-n${f.nivel}${plegada}`}>
                        <td className="mono">{conPuntos(f.codigo)}</td>
                        <th scope="row" className="lib-nombre" style={{ "--sangria": f.nivel - 1 } as CSSProperties}>
                          {f.rama && !buscando
                            ? <button type="button" className="lib-rama" aria-expanded={!cerradas.has(f.id)} onClick={() => alternar(f.id)}><Icono nombre="chevron-down" /><span>{f.nombre}</span></button>
                            : <span className="lib-suelta">{f.nombre}</span>}
                          <span className="plan-pie">
                            <span>{datos}</span>
                            {!f.activa && <span className="etq etq-aviso">Apagada</span>}
                            {f.personas && <button type="button" className="enlace lib-pantalla" aria-expanded={que === "personas"} aria-label={`Personas de ${f.nombre}`} onClick={() => abrir(f, "personas")}>Personas</button>}
                            {cambia && <button type="button" id={`${id}c${f.id}`} className="enlace lib-pantalla" aria-expanded={que === "cambiar"} aria-label={`Cambiar ${conPuntos(f.codigo)} ${f.nombre}`} onClick={() => abrir(f, "cambiar")}>Cambiar</button>}
                          </span>
                        </th>
                        {!borrador && <td className="num"><Saldo n={f.saldo} resta={resta(f)} /></td>}
                      </tr>
                      {que && (
                        <tr className={`plan-panel lib-pantalla${plegada}`}>
                          <td colSpan={borrador ? 2 : 3}>
                            {que === "cambiar" ? (
                              <>
                                <CerrarPanel cuenta={f} onClick={() => cerrarPanel(f.id)} />
                                <Cambios plan={plan.id} c={f} cuentas={cuentas} borrador={borrador} usos={usos} />
                                <CerrarPanel cuenta={f} onClick={() => cerrarPanel(f.id)} />
                              </>
                            ) : <PersonasCuenta key={`${f.id} ${vista.persona ?? ""}`} cuenta={f} hoy={hoy} inicial={vista.persona ?? ""} />}
                          </td>
                        </tr>
                      )}
                    </Fragment>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        {!borrador && <footer className="rep-pie lib-papel">{emision}</footer>}
      </article>
    </>
  );
}
