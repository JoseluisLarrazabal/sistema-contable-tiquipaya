"use client";

import { useState } from "react";
import { flushSync } from "react-dom";
import { useRouter } from "next/navigation";
import { AnularRecibos } from "@/components/anular-recibos";
import { BotonReimprimir } from "@/components/boton-reimprimir";
import { AjustarImpresion } from "@/components/recibos-impresos";
import { Icono } from "@/components/icono";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearMonto, parsearMonto } from "@/lib/dinero";
import type { Referencia } from "@/lib/envio-pendiente";
import { escribe, soloMira, type Rol } from "@/lib/menu";
import { DEVOLUCION_VACIA, estadoDelVehiculo, filtrarSocios, MONEDA_TEXTO, MOTIVOS_DEVOLUCION, validarDevolucion, vehiculoDelAhorro, type EntradaDevolucion, type Moneda } from "@/lib/tesoreria-entrada";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { useImprimir } from "../../cuentas/use-imprimir";
import { consultarAhorro, type Recibo } from "../acciones";
import { registrarDevolucion } from "./acciones";
import { EntraA, useCajas } from "../../caja/entra-a";
import { cajaElegida, type CajaCobro } from "@/lib/cajas-cobro";

// Un renglón por persona y vehículo; anterior: hoy el vehículo es de otra persona; baja: dado de baja.
type Socio = { persona_id: string; persona: string; codigo: string; vehiculo_id: string | null; placa: string | null; movil: string | null; linea: string | null; anterior: boolean; baja: boolean; moneda: Moneda; saldo: number | string };
type Hecha = { operacion_id: string; fecha: string; serie: string; numero: number; persona: string; moneda: Moneda; total: number | string; glosa: string | null; anulado: boolean; placa: string | null };
export type Datos = {
  hoy: string;
  campana: { desde: string; hasta: string; comunicado: string; abierta: boolean } | null;
  socios: Socio[];
  devuelto: { moneda: Moneda; total: number | string; cantidad: number }[];
  hechas: Hecha[];
};

const monto = (centavos: number, m: Moneda) => `${MONEDA_TEXTO[m]} ${formatearMonto(centavos)}`;
const dinero = (v: number | string, m: Moneda) => monto(aCentavos(Number(v)), m);
const recibo = (serie: string, n: number) => `${serie} ${String(n).padStart(6, "0")}`;
const deQue = (s: Socio) => `${vehiculoDelAhorro(s)}${estadoDelVehiculo(s) && ` (${estadoDelVehiculo(s)})`}`;

export function Devoluciones({ usuario, rol, datos, cajas: leidas }: { usuario: string; rol: Rol; datos: Datos | null; cajas: CajaCobro[] | null }) {
  const ir = useRouter();
  const [filtro, setFiltro] = useState("");
  const [elegido, setElegido] = useState<Referencia | null>(null);
  const [anular, setAnular] = useState<string | null>(null);
  const imp = useImprimir();
  const abierta = !!datos?.campana?.abierta;
  const anticipa = rol === "CON"; // venta de la línea o salud, con carta
  const puede = !soloMira(rol) && (abierta || anticipa);

  const envio = useEnvio<EntradaDevolucion, Recibo>({
    llave: "devolucion-pendiente", usuario, vacia: DEVOLUCION_VACIA, que: "la devolución",
    validar: (e) => validarDevolucion(e),
    registrar: registrarDevolucion,
    consultar: consultarAhorro,
    trasDescartar: "importe",
    alRechazar: () => ir.refresh(), // el saldo o la campaña pudieron cambiar en otro puesto
    alRestaurar: setElegido,
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  const importe = parsearMonto(f.importe);
  const moneda = f.moneda as Moneda;
  const socio = datos?.socios.find((s) => s.persona_id === f.persona && (s.vehiculo_id ?? "") === f.vehiculo && s.moneda === f.moneda);
  const anulado = !!doc && (doc.anulado || !!datos?.hechas.some((h) => h.operacion_id === doc.operacion_id && h.anulado));
  const cajas = useCajas(leidas);
  const caja = fase === "edicion" ? cajaElegida(cajas, "ahorro", f.moneda, f.caja) : f.caja;

  function elegir(s: Socio) {
    const ref = { nombre: s.persona, codigo: s.codigo };
    flushSync(() => {
      envio.nuevo();
      imp.limpiar();
      setElegido(ref);
      poner({ persona: s.persona_id, vehiculo: s.vehiculo_id ?? "", moneda: s.moneda, importe: formatearMonto(aCentavos(Number(s.saldo))).replaceAll(".", ""), tipo: abierta ? "ordinaria" : "anticipada" });
    });
    envio.recordar(ref);
    document.getElementById("dev-t")?.focus();
  }
  function cerrar() {
    flushSync(() => { envio.nuevo(); imp.limpiar(); setElegido(null); });
    document.getElementById("dev-filtro")?.focus();
  }

  const socios = filtrarSocios(datos?.socios ?? [], filtro);
  const totales = new Map<Moneda, number>();
  for (const s of datos?.socios ?? []) totales.set(s.moneda, (totales.get(s.moneda) ?? 0) + aCentavos(Number(s.saldo)));
  const c = datos?.campana;

  return (
    <>
      {!datos && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los ahorros. <button type="button" className="enlace" onClick={() => ir.refresh()}>Volver a leer</button></span></p>}
      {datos && (
        <p>{!c ? "Todavía no hay fechas de campaña."
          : c.abierta ? <><b>Campaña abierta</b> del {formatearFecha(c.desde)} al {formatearFecha(c.hasta)} · {c.comunicado}</>
          : c.desde > datos.hoy ? `La campaña empieza el ${formatearFecha(c.desde)} y termina el ${formatearFecha(c.hasta)} · ${c.comunicado}`
          : `La última campaña terminó el ${formatearFecha(c.hasta)}.`}
          {!abierta && anticipa && " Mientras tanto solo se devuelve por venta de la línea o por emergencia de salud, con la carta del socio."}</p>
      )}
      <p className="hint">Se devuelve lo ahorrado, sin interés y sin descontar deudas. Solo cuenta el ahorro registrado en este sistema.</p>

      {elegido && (
        <div className="caja">
          <h2 className="sec" id="dev-t" tabIndex={-1}>Devolver a {elegido.nombre}</h2>
          {socio && <p className="hint">{socio.vehiculo_id ? "Ahorro del vehículo " : ""}{deQue(socio)}</p>}
          {fase === "hecho" && doc ? (
            <div role="status" className="cta-hecho">
              <p className={anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={anulado ? "triangle-alert" : "check"} /><span>{anulado
                ? `La devolución ${recibo(doc.serie, doc.numero)} está anulada: el ahorro sigue a nombre del socio.`
                : `Devolución registrada: ${recibo(doc.serie, doc.numero)}. Entrega ${dinero(doc.importe, doc.moneda)}.`}</span></p>
              <p><button type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(doc.operacion_id)}>{imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button></p>
              <p className="err" role="alert">{imp.error}</p>
              <p><button type="button" className="btn btn-primary" autoFocus onClick={cerrar}>Listo</button></p>
            </div>
          ) : (
            <form className="frm" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(fase === "edicion" ? { caja } : undefined); }}>
              <div className="frm-campos">
                {anticipa && (
                  <div className="field">
                    <label htmlFor={id("tipo")}>Tipo de devolución</label>
                    <select id={id("tipo")} className="input" value={f.tipo} disabled={!editable} aria-invalid={invalido("tipo")} aria-describedby={desc("tipo")} onChange={(e) => poner({ tipo: e.target.value, motivo: "", carta: "" })}>
                      <option value="ordinaria" disabled={!abierta}>De la campaña{abierta ? "" : " (cerrada)"}</option>
                      <option value="anticipada">Anticipada, con carta</option>
                    </select>
                  </div>
                )}
                <div className="field">
                  <label htmlFor={id("importe")}>Importe ({MONEDA_TEXTO[moneda]})</label>
                  <input id={id("importe")} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={invalido("importe")}
                    aria-describedby={desc("importe", id("importe-h"))} onChange={(e) => poner({ importe: e.target.value })} />
                  <span id={id("importe-h")} className="hint">{socio ? `Ahorrado: ${dinero(socio.saldo, socio.moneda)}. ` : ""}{rol === "SEC" && "Se devuelve todo; una parte la registra Contabilidad."}</span>
                </div>
                {f.tipo === "anticipada" && (
                  <>
                    <div className="field">
                      <label htmlFor={id("motivo")}>Motivo</label>
                      <select id={id("motivo")} className="input" value={f.motivo} disabled={!editable} aria-invalid={invalido("motivo")} aria-describedby={desc("motivo")} onChange={(e) => poner({ motivo: e.target.value })}>
                        <option value="">Elige el motivo</option>
                        {Object.entries(MOTIVOS_DEVOLUCION).map(([k, t]) => <option key={k} value={k}>{t}</option>)}
                      </select>
                    </div>
                    <div className="field">
                      <label htmlFor={id("carta")}>Carta del socio</label>
                      <input id={id("carta")} className="input" maxLength={200} autoComplete="off" value={f.carta} readOnly={!editable} aria-invalid={invalido("carta")} aria-describedby={desc("carta", id("carta-h"))} onChange={(e) => poner({ carta: e.target.value })} />
                      <span id={id("carta-h")} className="hint">Fecha o número de la carta. Sale en el recibo.</span>
                    </div>
                  </>
                )}
              </div>
              <EntraA cajas={cajas} tipo="ahorro" moneda={f.moneda} etiqueta="Sale de" valor={caja} fijo={!editable} onChange={(c) => poner({ caja: c })} />
              <PieEnvio envio={envio} boton={importe ? `Devolver ${monto(importe, moneda)}` : "Devolver"} bloqueado={!puede} />
              {editable && <p><button type="button" className="enlace" onClick={cerrar}>Elegir a otro socio</button></p>}
            </form>
          )}
        </div>
      )}

      {datos && (
        <>
          <h2 className="sec" id="dev-socios">Ahorro por devolver</h2>
          <p>{totales.size === 0 ? "Ningún socio tiene ahorro por devolver." : <>Total: <b className="num">{[...totales].map(([m, t]) => monto(t, m)).join(" · ")}</b></>}</p>
          {totales.size > 0 && (
            <>
              <div className="field kdx-buscar">
                <label htmlFor="dev-filtro">Buscar en la lista</label>
                <input id="dev-filtro" className="input" type="search" autoComplete="off" placeholder="Nombre, código, placa o móvil" value={filtro} onChange={(e) => setFiltro(e.target.value)} />
              </div>
              <p className="sr" role="status">{filtro.trim() ? `${socios.length} en la lista` : ""}</p>
              <div className="recent" role="region" aria-labelledby="dev-socios" tabIndex={0}>
                <table className="tbl cta-tabla cta-mov" aria-labelledby="dev-socios">
                  <thead><tr><th scope="col">Socio</th><th scope="col" className="c-opc">Código</th><th scope="col">Vehículo</th><th scope="col" className="num">Ahorrado</th>{puede && <th scope="col"><span className="sr">Acciones</span></th>}</tr></thead>
                  <tbody>
                    {socios.map((s) => (
                      <tr key={`${s.persona_id}-${s.vehiculo_id}-${s.moneda}`}>
                        <td className="cut" title={s.persona}>{s.persona}</td>
                        <td className="c-opc">{s.codigo}</td>
                        <td className="cut">{deQue(s)}</td>
                        <td className="num">{dinero(s.saldo, s.moneda)}</td>
                        {puede && <td><button type="button" className="enlace" disabled={fase === "enviando" || fase === "pendiente"} aria-label={`Devolver a ${s.persona} su ahorro en ${s.moneda === "USD" ? "dólares" : "bolivianos"}, ${deQue(s)}`} onClick={() => elegir(s)}>Devolver</button></td>}
                      </tr>
                    ))}
                    {socios.length === 0 && <tr><td colSpan={puede ? 5 : 4} className="vacio">Nadie con ese dato tiene ahorro por devolver.</td></tr>}
                  </tbody>
                </table>
              </div>
            </>
          )}

          <div className="sec-head"><h2 className="sec" id="dev-hechas">Devoluciones hechas</h2>{!soloMira(rol) && <AjustarImpresion />}</div>
          {datos.devuelto.length > 0 && <p>Durante la campaña: <b className="num">{datos.devuelto.map((d) => `${dinero(d.total, d.moneda)} en ${d.cantidad} ${Number(d.cantidad) === 1 ? "recibo" : "recibos"}`).join(" · ")}</b></p>}
          {imp.error && fase !== "hecho" && <p className="err" role="alert">{imp.error}</p>}
          <div className="recent" role="region" aria-labelledby="dev-hechas" tabIndex={0}>
            <table className="tbl cta-tabla cta-mov" aria-labelledby="dev-hechas">
              <thead><tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Socio</th><th scope="col">Detalle</th><th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
              <tbody>
                {datos.hechas.map((h) => (
                  <tr key={h.operacion_id} className={h.anulado ? "void" : undefined}>
                    <td className="num">{formatearFecha(h.fecha)}</td>
                    <td className="num">{recibo(h.serie, h.numero)}{h.anulado && <span className="tag-void">Anulado</span>}</td>
                    <td className="cut" title={h.persona}>{h.persona}{h.placa && <span className="hint"> {formatearPlaca(h.placa)}</span>}</td>
                    <td className="cta-que">{h.glosa}</td>
                    <td className="num">{dinero(h.total, h.moneda)}</td>
                    <td>
                      {!soloMira(rol) && <BotonReimprimir recibo={recibo(h.serie, h.numero)} disabled={imp.imprimiendo} onClick={() => void imp.imprimir(h.operacion_id)} />}
                      {escribe(rol) && !h.anulado && <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${recibo(h.serie, h.numero)}`} onClick={() => setAnular(h.operacion_id)}>Anular</button>}
                    </td>
                  </tr>
                ))}
                {datos.hechas.length === 0 && <tr><td colSpan={6} className="vacio">Todavía no se devolvió ningún ahorro.</td></tr>}
              </tbody>
            </table>
          </div>
          {datos.hechas.length === 100 && <p className="hint">Se muestran las últimas 100.</p>}
        </>
      )}
      <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)} alAnular={() => ir.refresh()} />
      {imp.hoja}
    </>
  );
}
