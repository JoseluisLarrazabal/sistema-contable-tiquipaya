"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { formatearMonto, parsearMonto } from "@/lib/dinero";
import { CASOS, DEUDA_VACIA, esCaso, leerCuotas, MAX_CUOTAS, repartirCuotas, tipoDe, TIPOS, validarDeuda, type Caso, type Cuota } from "@/lib/obligaciones-entrada";
import { hoyContable } from "../../ahorros/datos";
import { catalogos, consultarDeuda, registrarDeuda } from "../acciones";
import { monto, simbolo } from "../comun";
import type { Catalogos, Moneda } from "../datos";
import { PieEnvio, useEnvio } from "../use-envio";
import { useImprimir } from "../use-imprimir";

type Persona = { nombre: string; codigo: string; vehiculo: string; placa: string | null };

const UNA_CUOTA = JSON.stringify([{ vencimiento: "", importe: "" }]);

export function NuevaDeuda({ usuario, inicial }: { usuario: string; inicial: Catalogos | null }) {
  const [cat, setCat] = useState<Catalogos | null>(inicial);
  const [persona, setPersona] = useState<Persona | null>(null);
  const [n, setN] = useState("3");
  const [primera, setPrimera] = useState("");
  const [errReparto, setErrReparto] = useState("");
  const buscador = useRef<ControlBusqueda>(null);
  const hoy = [cat?.hoy ?? "", hoyContable()].sort()[1]; // la mayor: cat.hoy puede ser de ayer si la pantalla pasó la medianoche abierta
  const imp = useImprimir();

  async function releer() {
    try {
      const r = await catalogos();
      if (r.ok) setCat(r.catalogos);
    } catch (e) {
      unstable_rethrow(e);
    }
  }

  // Al montar y cuando Next vuelve a mostrar la pantalla oculta (p. ej. tras registrar la tasa o marcar una cuenta): catálogos frescos.
  useEffect(() => {
    void releer(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
  }, []);

  const envio = useEnvio({
    llave: "obl-deuda-pendiente", usuario, vacia: DEUDA_VACIA, que: "la deuda",
    validar: (e) => validarDeuda(e, hoy),
    registrar: registrarDeuda,
    consultar: consultarDeuda,
    alRechazar: () => void releer(),
    alRestaurar: (p, e) => setPersona(p ? { ...p, vehiculo: e.vehiculo, placa: null } : null),
    trasDescartar: "importe",
    enfocar: { persona: () => buscador.current?.enfocar() },
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;

  const caso = esCaso(f.caso) ? f.caso : null;
  const def = caso ? CASOS[caso] : null;
  const tipo = tipoDe(f.caso, f.tipo);
  const caja = cat?.cajas.find((c) => c.codigo === f.caja);
  const moneda: Moneda = def?.efectivo ? ((caja?.moneda as Moneda) ?? "BOB") : (f.moneda as Moneda);
  const sabeMoneda = !!def && (!def.efectivo || !!caja);
  const cuentasDeuda = (cat?.deuda ?? []).filter((c) => c.tipo === tipo && c.moneda === moneda);
  const contrapartidas = (cat?.contrapartidas ?? []).filter((c) => def?.clases.includes(c.clase));
  const claseContra = contrapartidas.find((c) => c.codigo === f.contrapartida)?.clase;
  const conFondo = claseContra === "ingreso" || claseContra === "gasto";
  const cuotas = f.cuotas ? (leerCuotas(f.cuotas) ?? []) : null;
  const importe = parsearMonto(f.importe);
  const suma = (cuotas ?? []).reduce((s, c) => s + (parsearMonto(c.importe) ?? 0), 0);
  const faltaTasa = moneda === "USD" && !!cat && cat.tasa.valor === null && (def?.efectivo || f.fecha === hoy);

  const ponerCuotas = (lista: Cuota[]) => poner({ cuotas: JSON.stringify(lista) });
  function repartir() {
    const lista = importe === null ? null : repartirCuotas(importe, Number(n), primera);
    if (!lista) return setErrReparto(`Escribe primero el importe, de 1 a ${MAX_CUOTAS} cuotas y la fecha del primer vencimiento.`);
    setErrReparto("");
    ponerCuotas(lista);
  }

  function otra() {
    envio.nuevo();
    setPersona(null);
    setPrimera("");
    imp.limpiar();
    buscador.current?.limpiar();
  }

  if (fase === "hecho" && doc) {
    return (
      <div className="caja cta-hecho" role="status">
        <p className={doc.anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={doc.anulado ? "triangle-alert" : "check"} /><span>Deuda {doc.codigo} {doc.anulado ? "se registró y después se anuló" : "registrada"} por {monto(doc.importe, doc.moneda)}.</span></p>
        <p>{doc.serie ? <>Recibo <b className="num">{doc.serie} {String(doc.numero).padStart(6, "0")}</b>.</> : <>Asiento <b className="num">N.º {doc.asiento_numero}</b>{f.fecha && ` del ${formatearFecha(f.fecha)}`}, sin recibo: no se movió dinero.</>}</p>
        {doc.operacion_id && (doc.moneda === "BOB"
          ? <p><button type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(doc.operacion_id!)}>{imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button></p>
          : <p className="hint">El recibo impreso todavía no tiene formato en dólares.</p>)}
        <p className="err" role="alert">{imp.error}</p>
        <p><Link href={`/cuentas/${doc.obligacion_id}`} className="btn btn-primary" autoFocus>Ver la ficha de la deuda</Link>{" "}
          <button type="button" className="btn" onClick={otra}>Registrar otra</button></p>
        {imp.hoja}
      </div>
    );
  }

  return (
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(); }}>
      {!cat && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer las cajas y las cuentas. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>}
      <fieldset className="cta-casos" disabled={!editable}>
        <legend>¿Qué caso es?</legend>
        {(Object.keys(CASOS) as Caso[]).map((k, i) => (
          <label key={k}>
            <input type="radio" name="caso" id={i === 0 ? id("caso") : undefined} value={k} checked={f.caso === k}
              onChange={() => poner({ caso: k, cuenta: "", caja: "", contrapartida: "", fondo: "", tasa_pactada: "", fecha: CASOS[k].efectivo ? "" : hoy, ...(k === "plan" ? { cuotas: UNA_CUOTA, vencimiento: "" } : f.caso === "plan" ? { cuotas: "" } : {}) })} />
            <span><b>{CASOS[k].titulo}</b><small>{CASOS[k].ayuda}</small></span>
          </label>
        ))}
      </fieldset>

      {def && (
        <>
          {def.tipo === null && (
            <div className="field">
              <label htmlFor={id("tipo")}>¿Quién debe?</label>
              <select id={id("tipo")} className="input" value={f.tipo} disabled={!editable} aria-invalid={invalido("tipo")} aria-describedby={desc("tipo")} onChange={(e) => poner({ tipo: e.target.value, cuenta: "" })}>
                <option value="cobrar">Nos deben (por cobrar)</option>
                <option value="pagar">Debemos (por pagar)</option>
              </select>
            </div>
          )}

          <fieldset className="eg-ben" disabled={!editable}>
            <legend>Persona</legend>
            <CajaBusqueda ref={buscador} etiqueta={tipo === "pagar" ? "A quién le debemos" : "Quién nos debe"} placeholder="Nombre, documento, código o placa" ocupado={!editable}
              errorId={invalido("persona") ? id("falla") : undefined}
              alElegir={(x) => {
                const elegida = { nombre: x.nombre, codigo: x.persona_codigo, vehiculo: x.vehiculo_id ?? "", placa: x.placa_actual };
                envio.recordar({ nombre: x.nombre, codigo: x.persona_codigo });
                setPersona(elegida);
                poner({ persona: x.persona_id, vehiculo: elegida.vehiculo });
              }}
              alEditar={() => { envio.recordar(null); setPersona(null); poner({ persona: "", vehiculo: "" }); }} />
            <p className="hint" role="status">{persona ? `${persona.nombre} · Cód. ${persona.codigo}.` : "Elige a la persona de la lista."}{" "}
              {!persona && <>¿No está? <Link href="/socios/persona/nueva" className="enlace">Regístrala primero</Link>.</>}</p>
            {(persona?.vehiculo || f.vehiculo) && (
              <label className="eg-modo">
                <span><input type="checkbox" checked={!!f.vehiculo} onChange={(e) => poner({ vehiculo: e.target.checked ? (persona?.vehiculo ?? "") : "" })} />{" "}
                  Anotar el vehículo {persona?.placa ? formatearPlaca(persona.placa) : "de la persona"}</span>
              </label>
            )}
          </fieldset>

          <div className="frm-campos">
            {def.efectivo ? (
              <div className="field">
                <label htmlFor={id("caja")}>{caso === "entregado" ? "Sale de la caja" : "Entra a la caja"}</label>
                <select id={id("caja")} className="input" value={f.caja} disabled={!editable} aria-invalid={invalido("caja")} aria-describedby={desc("caja", id("caja-h"))} onChange={(e) => poner({ caja: e.target.value, cuenta: "", tasa_pactada: "" })}>
                  <option value="">Elige la caja</option>
                  {cat?.cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre} ({simbolo(c.moneda as Moneda)})</option>)}
                </select>
                <span id={id("caja-h")} className="hint">La fecha es la de hoy, {formatearFecha(hoy)}.</span>
              </div>
            ) : (
              <>
                <div className="field">
                  <label htmlFor={id("moneda")}>Moneda</label>
                  <select id={id("moneda")} className="input" value={f.moneda} disabled={!editable} aria-invalid={invalido("moneda")} aria-describedby={desc("moneda")} onChange={(e) => poner({ moneda: e.target.value, cuenta: "", tasa_pactada: "" })}>
                    <option value="BOB">Bolivianos (Bs)</option>
                    <option value="USD">Dólares (USD)</option>
                  </select>
                </div>
                <div className="field">
                  <label htmlFor={id("fecha")}>Fecha de la deuda</label>
                  <input id={id("fecha")} type="date" className="input" value={f.fecha} max={hoy} readOnly={!editable} aria-invalid={invalido("fecha")} aria-describedby={desc("fecha")} onChange={(e) => poner({ fecha: e.target.value })} />
                </div>
              </>
            )}
            <div className="field">
              <label htmlFor={id("importe")}>Importe{sabeMoneda ? ` (${simbolo(moneda)})` : ""}</label>
              <input id={id("importe")} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={invalido("importe")}
                aria-describedby={desc("importe", id("importe-h"))} onChange={(e) => poner({ importe: e.target.value })} />
              <span id={id("importe-h")} className="hint">{caso === "anterior" ? "Solo lo que falta pagar hoy." : "Como 1500 o 1500,50."}</span>
            </div>
            {sabeMoneda && moneda === "USD" && (
              <div className="field">
                <label htmlFor={id("tasa_pactada")}>Tasa pactada (opcional)</label>
                <input id={id("tasa_pactada")} className="input num" inputMode="decimal" autoComplete="off" value={f.tasa_pactada} readOnly={!editable} aria-invalid={invalido("tasa_pactada")}
                  aria-describedby={desc("tasa_pactada", id("pactada-h"))} onChange={(e) => poner({ tasa_pactada: e.target.value })} />
                <span id={id("pactada-h")} className="hint">Bs por dólar acordados con la persona. No se puede agregar ni cambiar después.</span>
              </div>
            )}
            <div className="field">
              <label htmlFor={id("cuenta")}>Cuenta donde queda la deuda</label>
              <select id={id("cuenta")} className="input" value={f.cuenta} disabled={!editable || !sabeMoneda} aria-invalid={invalido("cuenta")} aria-describedby={desc("cuenta", id("cuenta-h"))} onChange={(e) => poner({ cuenta: e.target.value })}>
                <option value="">{sabeMoneda ? "Elige la cuenta" : "Elige primero la caja"}</option>
                {cuentasDeuda.map((c) => <option key={c.cuenta_codigo} value={c.cuenta_codigo}>{c.cuenta_codigo} · {c.nombre}</option>)}
              </select>
              <span id={id("cuenta-h")} className="hint">{cat && sabeMoneda && tipo && cuentasDeuda.length === 0
                ? <>No hay una cuenta «{TIPOS[tipo].titulo.toLowerCase()}» en {simbolo(moneda)}. <Link href="/configuracion/deudas" className="enlace">Marcar una</Link>.</> : ""}</span>
            </div>
            {!def.efectivo && (
              <div className="field">
                <label htmlFor={id("contrapartida")}>{caso === "reconocida" || caso === "plan" ? "Cuenta del ingreso" : caso === "compra" ? "Cuenta del gasto o de lo comprado" : "Cuenta de patrimonio"}</label>
                <select id={id("contrapartida")} className="input" value={f.contrapartida} disabled={!editable} aria-invalid={invalido("contrapartida")} aria-describedby={desc("contrapartida")} onChange={(e) => poner({ contrapartida: e.target.value, fondo: "" })}>
                  <option value="">Elige la cuenta</option>
                  {contrapartidas.map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nombre}</option>)}
                </select>
              </div>
            )}
            {!def.efectivo && conFondo && (
              <div className="field">
                <label htmlFor={id("fondo")}>Fondo</label>
                <select id={id("fondo")} className="input" value={f.fondo} disabled={!editable} aria-invalid={invalido("fondo")} aria-describedby={desc("fondo")} onChange={(e) => poner({ fondo: e.target.value })}>
                  <option value="">Elige el fondo</option>
                  {cat?.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
                </select>
              </div>
            )}
          </div>
          {faltaTasa && (
            <p className="err" role="alert"><Icono nombre="circle-alert" /><span>Falta la tasa de cambio de hoy: sin ella no se registra una deuda en dólares. <Link href="/configuracion/cambio" className="enlace">Registrar la tasa de hoy</Link>.</span></p>
          )}

          <div className="field">
            <label htmlFor={id("descripcion")}>Descripción</label>
            <textarea id={id("descripcion")} className="input eg-glosa" maxLength={500} value={f.descripcion} readOnly={!editable} aria-invalid={invalido("descripcion")} aria-describedby={desc("descripcion")} onChange={(e) => poner({ descripcion: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor={id("respaldo")}>Respaldo (opcional)</label>
            <input id={id("respaldo")} className="input" maxLength={200} autoComplete="off" value={f.respaldo} readOnly={!editable} aria-invalid={invalido("respaldo")} aria-describedby={desc("respaldo")} placeholder="Acta, contrato o factura" onChange={(e) => poner({ respaldo: e.target.value })} />
          </div>

          <fieldset className="eg-ben" disabled={!editable}>
            <legend>Cuándo se paga</legend>
            <div className="eg-modo">
              <label><input type="radio" name={id("plazo")} checked={!cuotas} onChange={() => poner({ cuotas: "" })} />Una sola fecha (o ninguna)</label>
              <label><input type="radio" name={id("plazo")} checked={!!cuotas} onChange={() => poner({ cuotas: UNA_CUOTA, vencimiento: "" })} />En cuotas</label>
            </div>
            {!cuotas ? (
              <div className="field">
                <label htmlFor={id("vencimiento")}>Vence (opcional)</label>
                <input id={id("vencimiento")} type="date" className="input" value={f.vencimiento} aria-invalid={invalido("vencimiento")} aria-describedby={desc("vencimiento")} onChange={(e) => poner({ vencimiento: e.target.value })} />
              </div>
            ) : (
              <>
                <div className="frm-campos">
                  <div className="field"><label htmlFor={id("cuotas")}>Número de cuotas</label>
                    <input id={id("cuotas")} className="input num" inputMode="numeric" autoComplete="off" value={n} aria-describedby={desc("cuotas")} onChange={(e) => setN(e.target.value)} /></div>
                  <div className="field"><label htmlFor={id("primera")}>Primer vencimiento</label>
                    <input id={id("primera")} type="date" className="input" value={primera} onChange={(e) => setPrimera(e.target.value)} /></div>
                </div>
                <p><button type="button" className="btn" onClick={repartir}>Repartir en cuotas mensuales</button></p>
                <p className="err" role="alert">{errReparto}</p>
                {cuotas.map((c, i) => (
                  <fieldset key={i} className="cta-linea">
                    <legend>Cuota {i + 1}</legend>
                    <div className="field"><label htmlFor={id(`cv${i}`)}>Vence</label>
                      <input id={id(`cv${i}`)} type="date" className="input" value={c.vencimiento} onChange={(e) => ponerCuotas(cuotas.map((x, j) => (j === i ? { ...x, vencimiento: e.target.value } : x)))} /></div>
                    <div className="field"><label htmlFor={id(`ci${i}`)}>Importe</label>
                      <input id={id(`ci${i}`)} className="input num" inputMode="decimal" autoComplete="off" value={c.importe} onChange={(e) => ponerCuotas(cuotas.map((x, j) => (j === i ? { ...x, importe: e.target.value } : x)))} /></div>
                    {cuotas.length > 1 && <button type="button" className="enlace enlace-peligro" aria-label={`Quitar la cuota ${i + 1}`} onClick={() => ponerCuotas(cuotas.filter((_, j) => j !== i))}>Quitar</button>}
                  </fieldset>
                ))}
                {cuotas.length < MAX_CUOTAS && <p><button type="button" className="btn" onClick={() => ponerCuotas([...cuotas, { vencimiento: "", importe: "" }])}>Agregar cuota</button></p>}
                <p className={importe !== null && suma === importe ? "hint" : "eg-quedaria bad"} role="status">Las cuotas suman {formatearMonto(suma)} de {importe === null ? "—" : formatearMonto(importe)}.</p>
              </>
            )}
          </fieldset>

          <PieEnvio envio={envio} bloqueado={!cat || faltaTasa}
            boton={importe !== null && sabeMoneda && importe > 0 ? `Registrar deuda de ${simbolo(moneda)} ${formatearMonto(importe)}` : "Registrar deuda"} />
        </>
      )}
    </form>
  );
}
