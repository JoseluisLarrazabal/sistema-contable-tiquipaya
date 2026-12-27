"use client";

import { useState } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto, parsearMonto } from "@/lib/dinero";
import { aplicadoUsd, bsParaSaldar, cajaSirve, desvioDeTasa, firmaPago, PAGO_VACIO, tasaMillonesimas, textoMonto, TIPOS, validarPago } from "@/lib/obligaciones-entrada";
import { tasaTexto } from "@/lib/tesoreria-entrada";
import { hoyContable } from "../../ahorros/datos";
import { consultarPago, registrarPago } from "../acciones";
import { monto, simbolo } from "../comun";
import type { Catalogos, Ficha, Moneda } from "../datos";
import { PieEnvio, useEnvio } from "../use-envio";
import { useImprimir } from "../use-imprimir";

export function Cobro({ ficha, catalogos, usuario, puede, alCambiar }: { ficha: Ficha; catalogos: Catalogos; usuario: string; puede: boolean; alCambiar: () => void }) {
  const palabras = TIPOS[ficha.tipo];
  const saldo = aCentavos(Number(ficha.saldo));
  const [sinTasaUsada, setSinTasaUsada] = useState("");
  const [abierta, setAbierta] = useState(false);
  const imp = useImprimir();
  const todas = ficha.tipo === "pagar" ? [...catalogos.cajas, ...catalogos.bancos] : catalogos.cajas; // lo cobrado llega al banco con un traspaso
  const cajas = todas.filter((c) => cajaSirve(ficha.tipo, ficha.moneda, c.moneda as Moneda));
  const monedaDe = (codigo: string) => (todas.find((c) => c.codigo === codigo)?.moneda as Moneda | undefined) ?? null;
  const esBanco = (codigo: string) => todas.some((c) => c.codigo === codigo && c.tipo === "banco");
  const faltaTasaDe = (m: Moneda | null) => m === "USD" && catalogos.tasa.valor === null;
  const contable = catalogos.tasa.valor ?? catalogos.tasa.ultima?.valor ?? null;
  const desvioDe = (e: { caja: string; importe: string; tc_real: string }) => {
    const c = parsearMonto(e.importe), t = tasaMillonesimas(e.tc_real);
    return ficha.moneda === "USD" && monedaDe(e.caja) === "BOB" && c !== null && c > 0 && t !== null ? desvioDeTasa(c, t, contable, saldo) : null;
  };

  const envio = useEnvio({
    llave: `obl-pago-pendiente:${ficha.id}`, usuario, vacia: { ...PAGO_VACIO, obligacion: ficha.id }, que: `el ${palabras.movimiento.toLowerCase()}`,
    validar: (e, reintento) => {
      const m = monedaDe(e.caja);
      if (!reintento && faltaTasaDe(m)) return { ok: false, campo: "caja", error: "Falta la tasa de cambio de hoy." };
      const v = validarPago(e, reintento ? undefined : { tipo: ficha.tipo, moneda: ficha.moneda, saldo, monedaCaja: m, hoy: [catalogos.hoy, hoyContable()].sort()[1], banco: esBanco(e.caja) });
      if (v.ok && !reintento && desvioDe(e) && e.confirmada !== firmaPago(e)) return { ok: false, campo: "confirmar", error: "Confirma la tasa usada antes de registrar." };
      return v;
    },
    registrar: registrarPago,
    consultar: consultarPago,
    trasDescartar: "importe",
    alRegistrar: alCambiar,
    alRechazar: alCambiar,
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;

  const monedaCaja = monedaDe(f.caja);
  const conTasa = ficha.moneda === "USD" && monedaCaja === "BOB";
  const importe = parsearMonto(f.importe);
  const tasa = tasaMillonesimas(f.tc_real);
  const retiene = ficha.tipo === "pagar" && ficha.moneda === "BOB"; // la base lo vuelve a exigir
  const retenido = retiene ? (parsearMonto(f.ret_importe) ?? 0) : 0;
  const aplicado = retenido > 0 && importe !== null ? importe + retenido : conTasa && importe !== null && importe > 0 && tasa !== null ? aplicadoUsd(importe, tasa, saldo) : null;
  const baja = aplicado ?? (conTasa ? null : importe); // lo que baja la deuda, en su moneda
  const unaFecha = ficha.cuotas.length === 1; // la base lo vuelve a exigir
  const faltaTasa = faltaTasaDe(monedaCaja);
  const desvio = envio.falla?.campo === "confirmar" ? desvioDe(f) : null;
  // Lo recién registrado pudo anularse desde la lista de movimientos.
  const anulado = !!doc && (doc.anulado || ficha.movimientos.some((m) => m.id === doc.movimiento_id && m.anulado));

  function saldarTodo() {
    if (conTasa && tasa === null) return setSinTasaUsada("Escribe primero la tasa usada.");
    setSinTasaUsada("");
    poner({ nueva_fecha: "", importe: textoMonto(conTasa ? bsParaSaldar(saldo, tasa!) : Math.max(0, saldo - retenido)) });
  }

  // Sin permiso o sin saldo no se ofrece, pero un envío sin respuesta o recién registrado se sigue mostrando.
  if (!puede && fase === "edicion" && !envio.falla) return null;

  return (
    <div className="caja">
      <h2 className="sec">{palabras.verbo}</h2>
      {fase === "hecho" && doc ? (
        <div role="status" className="cta-hecho">
          <p className={anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={anulado ? "triangle-alert" : "check"} /><span>{anulado
            ? `El ${palabras.movimiento.toLowerCase()} ${doc.serie} ${String(doc.numero).padStart(6, "0")} está anulado: la deuda no bajó.`
            : `${palabras.movimiento} registrado: ${doc.serie} ${String(doc.numero).padStart(6, "0")}. La deuda baja ${monto(doc.importe, doc.moneda)}.`}</span></p>
          {doc.operacion_id && <p><button type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(doc.operacion_id!)}>{imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button></p>}
          <p className="err" role="alert">{imp.error}</p>
          <p><button type="button" className="btn btn-primary" autoFocus onClick={() => { envio.nuevo(); imp.limpiar(); }}>Listo</button></p>
          {imp.hoja}
        </div>
      ) : (
        <form className="frm" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(); }}>
          {puede && saldo < 10 && <p className="hint">El saldo es menor a 0,10 y no cabe en un recibo: condónalo.</p>}
          {cajas.length === 0 && <p className="hint">No hay una caja general{ficha.tipo === "pagar" && " ni un banco general"} en {simbolo(ficha.moneda)}. Se crea en <Link href="/configuracion/cajas" className="enlace">Cajas</Link>.</p>}
          <div className="frm-campos">
            <div className="field">
              <label htmlFor={id("caja")}>{ficha.tipo === "cobrar" ? "Entra a la caja" : "Sale de"}</label>
              <select id={id("caja")} className="input" value={f.caja} disabled={!editable} aria-invalid={invalido("caja")} aria-describedby={desc("caja", id("caja-h"))} onChange={(e) => poner({ caja: e.target.value, tc_real: "", respaldo: "" })}>
                <option value="">Elige la caja</option>
                {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre} ({simbolo(c.moneda as Moneda)})</option>)}
              </select>
              <span id={id("caja-h")} className="hint">La fecha es la de hoy.</span>
            </div>
            {(f.respaldo || esBanco(f.caja)) && (
              <div className="field">
                <label htmlFor={id("respaldo")}>Cheque o transferencia</label>
                <input id={id("respaldo")} className="input" maxLength={200} autoComplete="off" spellCheck={false} value={f.respaldo} readOnly={!editable} aria-invalid={invalido("respaldo")}
                  aria-describedby={desc("respaldo", id("respaldo-h"))} onChange={(e) => poner({ respaldo: e.target.value })} />
                <span id={id("respaldo-h")} className="hint">Número del cheque o de la transferencia.</span>
              </div>
            )}
            {conTasa && (
              <div className="field">
                <label htmlFor={id("tc_real")}>Tasa usada (Bs por dólar)</label>
                <input id={id("tc_real")} className="input num" inputMode="decimal" autoComplete="off" value={f.tc_real} readOnly={!editable} aria-invalid={invalido("tc_real")}
                  aria-describedby={desc("tc_real", id("tc-h"))} onChange={(e) => { setSinTasaUsada(""); poner({ tc_real: e.target.value }); }} />
                <span id={id("tc-h")} className="hint">La que se acordó con la persona.{catalogos.tasa.valor !== null ? ` Tasa contable de hoy: ${tasaTexto(catalogos.tasa.valor)}.` : ""}</span>
              </div>
            )}
            <div className="field">
              <label htmlFor={id("importe")}>{retenido > 0 ? "Importe que se entrega" : "Importe"}{monedaCaja ? ` (${simbolo(monedaCaja)})` : ""}</label>
              <input id={id("importe")} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={invalido("importe")}
                aria-describedby={desc("importe", id("importe-h"))} onChange={(e) => poner({ importe: e.target.value })} />
              <span id={id("importe-h")} className="hint" role="status">
                {aplicado === null ? `Saldo: ${monto(ficha.saldo, ficha.moneda)}.`
                  : aplicado > saldo ? "Es más que el saldo de la deuda."
                  : `Baja la deuda ${monto(aplicado / 100, ficha.moneda)}${aplicado === saldo ? ": queda saldada." : `; quedan ${monto((saldo - aplicado) / 100, ficha.moneda)}.`}`}
              </span>
            </div>
            {(f.nueva_fecha || (unaFecha && baja !== null && baja > 0 && baja < saldo)) && (
              <div className="field">
                <label htmlFor={id("nueva_fecha")}>Nueva fecha del saldo (opcional)</label>
                <FechaTexto id={id("nueva_fecha")} className="input" value={f.nueva_fecha} readOnly={!editable} aria-invalid={invalido("nueva_fecha")}
                  aria-describedby={desc("nueva_fecha", id("nueva-h"))} onChange={(e) => poner({ nueva_fecha: e.target.value })} />
                <span id={id("nueva-h")} className="hint">{ficha.vence ? `Si la dejas vacía, sigue la del ${formatearFecha(ficha.vence)}.` : "Hoy la deuda no tiene fecha."}</span>
              </div>
            )}
          </div>
          {editable && monedaCaja && <p><button type="button" className="btn" onClick={saldarTodo}>Saldar todo</button></p>}
          <p className="err" role="alert">{sinTasaUsada}</p>
          {retiene && (
            <details className="acc cta-acc" open={abierta || !!(f.ret_importe || f.ret_cuenta || f.ret_fondo || f.ret_motivo)} onToggle={(e) => setAbierta(e.currentTarget.open)}>
              <summary>Retener una parte</summary>
              <div className="cta-cuerpo">
                <p className="hint">Lo que no se devuelve, por ejemplo por daños en un departamento. Baja la deuda junto con lo entregado y queda como ingreso, en el mismo asiento.</p>
                <div className="frm-campos">
                  <div className="field">
                    <label htmlFor={id("ret_importe")}>Importe retenido (Bs)</label>
                    <input id={id("ret_importe")} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.ret_importe} readOnly={!editable} aria-invalid={invalido("ret_importe")} aria-describedby={desc("ret_importe")} onChange={(e) => poner({ ret_importe: e.target.value })} />
                  </div>
                  <div className="field">
                    <label htmlFor={id("ret_motivo")}>Motivo</label>
                    <input id={id("ret_motivo")} className="input" maxLength={200} autoComplete="off" value={f.ret_motivo} readOnly={!editable} aria-invalid={invalido("ret_motivo")} aria-describedby={desc("ret_motivo")} onChange={(e) => poner({ ret_motivo: e.target.value })} />
                  </div>
                  <div className="field">
                    <label htmlFor={id("ret_cuenta")}>Cuenta del ingreso</label>
                    <select id={id("ret_cuenta")} className="input" value={f.ret_cuenta} disabled={!editable} aria-invalid={invalido("ret_cuenta")} aria-describedby={desc("ret_cuenta")} onChange={(e) => poner({ ret_cuenta: e.target.value })}>
                      <option value="">Elige la cuenta</option>
                      {catalogos.contrapartidas.filter((c) => c.clase === "ingreso").map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nombre}</option>)}
                    </select>
                  </div>
                  <div className="field">
                    <label htmlFor={id("ret_fondo")}>Fondo</label>
                    <select id={id("ret_fondo")} className="input" value={f.ret_fondo} disabled={!editable} aria-invalid={invalido("ret_fondo")} aria-describedby={desc("ret_fondo")} onChange={(e) => poner({ ret_fondo: e.target.value })}>
                      <option value="">Elige el fondo</option>
                      {catalogos.fondos.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
                    </select>
                  </div>
                </div>
              </div>
            </details>
          )}
          <div className="frm-campos">
            <div className="field">
              <label htmlFor={id("a_nombre_de")}>{ficha.tipo === "cobrar" ? "Recibimos de (opcional)" : "Entregado a (opcional)"}</label>
              <input id={id("a_nombre_de")} className="input" maxLength={200} autoComplete="off" placeholder={ficha.persona} value={f.a_nombre_de} readOnly={!editable} aria-invalid={invalido("a_nombre_de")} aria-describedby={desc("a_nombre_de")} onChange={(e) => poner({ a_nombre_de: e.target.value })} />
            </div>
            <div className="field">
              <label htmlFor={id("glosa")}>Glosa (opcional)</label>
              <input id={id("glosa")} className="input" maxLength={500} autoComplete="off" value={f.glosa} readOnly={!editable} aria-invalid={invalido("glosa")} aria-describedby={desc("glosa")} onChange={(e) => poner({ glosa: e.target.value })} />
            </div>
          </div>
          {faltaTasa && <p className="err" role="alert"><Icono nombre="circle-alert" /><span>Falta la tasa de cambio de hoy. <Link href="/configuracion/cambio" className="enlace">Registrar la tasa de hoy</Link>.</span></p>}
          {desvio && importe !== null && tasa !== null && contable !== null && (
            <div className="warn eg-dup cta-confirma" role="alert" id={id("confirmar")} tabIndex={-1}>
              <Icono nombre="triangle-alert" />
              <span>La tasa usada es <b className="num">{tasaTexto(tasa / 1_000_000)}</b> Bs por dólar y la {catalogos.tasa.valor === null ? "última tasa contable" : "tasa contable de hoy"} es <b className="num">{tasaTexto(contable)}</b>: se aleja un <b className="num">{desvio.porcentaje.toFixed(1).replace(".", ",")} %</b>. A la tasa contable serían <b className="num">{monto(desvio.aContable / 100, "BOB")}</b> y vas a registrar <b className="num">{monto(importe / 100, "BOB")}</b>: <b className="num">{monto(Math.abs(desvio.aContable - importe) / 100, "BOB")}</b> {importe < desvio.aContable ? "menos" : "más"}. ¿La tasa es correcta?</span>
              <button type="button" className="btn" onClick={() => void envio.enviar({ confirmada: firmaPago(f) })}>Sí, registrar el cobro</button>
              <button type="button" className="enlace" onClick={() => { poner({ tc_real: f.tc_real }); document.getElementById(id("tc_real"))?.focus(); }}>Revisar la tasa</button>
            </div>
          )}
          <PieEnvio envio={envio} bloqueado={faltaTasa || !puede}
            boton={importe !== null && importe > 0 && monedaCaja ? `${palabras.verbo} ${simbolo(monedaCaja)} ${formatearMonto(importe)}` : palabras.verbo} />
        </form>
      )}
    </div>
  );
}
