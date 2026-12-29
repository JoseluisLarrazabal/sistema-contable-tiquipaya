"use client";

import { useRef, useState } from "react";
import { flushSync } from "react-dom";
import { useRouter } from "next/navigation";
import { AnularRecibos } from "@/components/anular-recibos";
import { BotonReimprimir } from "@/components/boton-reimprimir";
import type { ControlBusqueda } from "@/components/caja-busqueda";
import { Icono } from "@/components/icono";
import { AjustarImpresion } from "@/components/recibos-impresos";
import { cajaElegida } from "@/lib/cajas-cobro";
import { formatearPlaca } from "@/lib/buscar";
import { llaveDe } from "@/lib/contingencia";
import { aCentavos, formatearMonto, parsearMonto } from "@/lib/dinero";
import { escribe, type Rol } from "@/lib/menu";
import { ahorroCerrado } from "@/lib/plazos";
import { soloElUltimo } from "@/lib/ultimo-pedido";
import { AHORRO_VACIO, MONEDA_TEXTO, validarAhorro, type EntradaAhorro, type Moneda } from "@/lib/tesoreria-entrada";
import { EntraA, useCajas } from "../caja/entra-a";
import { useFijarPapel, usePapel } from "../caja/contingencia/papel";
import { PieEnvio, useEnvio } from "../cuentas/use-envio";
import { useImprimir } from "../cuentas/use-imprimir";
import { ahorroDeSocio, consultarAhorro, registrarAhorro, type Recibo } from "./acciones";
import type { Registro } from "./datos";
import { ElegirVehiculo } from "./elegir-vehiculo";

const monto = (v: number | string, m: Moneda) => `${MONEDA_TEXTO[m]} ${formatearMonto(aCentavos(Number(v)))}`;
const numero = (serie: string, n: number) => `${serie} ${String(n).padStart(6, "0")}`;

export function Registrar({ usuario, rol, inicial }: { usuario: string; rol: Rol; inicial: Registro }) {
  const { hoy, cierre, cajas: leidas } = inicial;
  const ir = useRouter();
  const papel = usePapel(); // recibo del talonario de contingencia
  const [elegido, setElegido] = useState<{ texto: string; nombre: string } | null>(null);
  const [ahorrado, setAhorrado] = useState(""); // lo que ya tiene en ese vehículo
  const [ultimo] = useState(soloElUltimo);
  const [anular, setAnular] = useState<string | null>(null);
  const buscador = useRef<ControlBusqueda>(null);
  const imp = useImprimir();
  const sinPlazo = cierre !== null && !escribe(rol); // fuera de plazo solo registra Contabilidad, con un motivo

  const envio = useEnvio<EntradaAhorro, Recibo>({
    llave: llaveDe("ahorro-pendiente", papel), usuario, vacia: AHORRO_VACIO, que: "el ahorro",
    validar: (e) => validarAhorro(e),
    registrar: (clave, e) => registrarAhorro(clave, e, papel),
    consultar: consultarAhorro,
    trasDescartar: "importe",
    enfocar: { persona: () => buscador.current?.enfocar() },
    alRechazar: () => ir.refresh(), // la tasa o el plazo pudieron cambiar en otro puesto
    alRestaurar: (p) => setElegido(p && { texto: `${p.nombre} · Cód. ${p.codigo}`, nombre: p.nombre }),
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  useFijarPapel(fase === "enviando" || fase === "pendiente");
  const cajas = useCajas(leidas);
  const caja = fase === "edicion" ? cajaElegida(cajas, "ahorro", f.moneda, f.caja) : f.caja;
  const moneda = f.moneda as Moneda;
  const importe = parsearMonto(f.importe);

  async function leerAhorrado(persona: string, vehiculo: string | null) {
    setAhorrado("");
    const r = await ultimo(async () => (vehiculo ? ahorroDeSocio(persona, vehiculo) : null));
    if (!r?.v) return;
    const suyos = r.v.ok ? r.v.saldos.filter((s) => s.persona_id === persona && s.vehiculo_id === vehiculo) : null;
    setAhorrado(!suyos ? "No se pudo leer lo ahorrado." : `Ya ahorrado en este vehículo: ${suyos.length ? suyos.map((s) => monto(s.saldo, s.moneda)).join(" · ") : "nada todavía"}.`);
  }
  function nuevo() {
    flushSync(() => { envio.nuevo(); imp.limpiar(); setElegido(null); setAhorrado(""); });
    buscador.current?.limpiar();
    buscador.current?.enfocar();
  }

  return (
    <>
      <div className="caja">
        {fase === "hecho" && doc ? (
          <div role="status" className="cta-hecho">
            <p className={doc.anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={doc.anulado ? "triangle-alert" : "check"} /><span>{doc.anulado
              ? `El ahorro ${numero(doc.serie, doc.numero)} está anulado: ese dinero ya no está en la caja de ahorro.`
              : `Ahorro registrado: ${numero(doc.serie, doc.numero)}, ${monto(doc.importe, doc.moneda)}${elegido ? ` de ${elegido.nombre}` : ""}.`}</span></p>
            <p><button type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(doc.operacion_id)}>{imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button></p>
            <p className="err" role="alert">{imp.error}</p>
            <p><button type="button" className="btn btn-primary" autoFocus onClick={nuevo}>Nuevo ahorro</button></p>
          </div>
        ) : (
          <form className="frm" noValidate onSubmit={(e) => { e.preventDefault(); if (!sinPlazo || fase === "pendiente") void envio.enviar(fase === "edicion" ? { caja } : undefined); }}>
            <ElegirVehiculo ref={buscador} ocupado={!editable} elegido={elegido?.texto} errorId={invalido("persona") && id("falla")}
              alElegir={(v) => {
                poner({ persona: v?.persona_id ?? "", vehiculo: v?.vehiculo_id ?? "" });
                setElegido(v);
                envio.recordar(v && { nombre: v.nombre, codigo: v.codigo });
                void leerAhorrado(v?.persona_id ?? "", v?.vehiculo_id ?? null);
              }} />
            {ahorrado && <p className="hint" role="status">{ahorrado}</p>}
            <div className="frm-campos">
              <div className="field">
                <label htmlFor={id("moneda")}>Moneda</label>
                <select id={id("moneda")} className="input" value={f.moneda} disabled={!editable} aria-invalid={invalido("moneda")} aria-describedby={desc("moneda")} onChange={(e) => poner({ moneda: e.target.value, caja: "" })}>
                  <option value="BOB">Bolivianos (Bs)</option>
                  <option value="USD">Dólares (USD)</option>
                </select>
              </div>
              <div className="field">
                <label htmlFor={id("importe")}>Importe ({MONEDA_TEXTO[moneda]})</label>
                <input id={id("importe")} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={invalido("importe")}
                  aria-describedby={desc("importe")} onChange={(e) => poner({ importe: e.target.value })} />
              </div>
              {cierre && !sinPlazo && (
                <div className="field">
                  <label htmlFor={id("motivo")}>Motivo de recibirlo fuera de plazo</label>
                  <input id={id("motivo")} className="input" autoComplete="off" maxLength={200} value={f.motivo} readOnly={!editable} aria-invalid={invalido("motivo")}
                    aria-describedby={desc("motivo", id("motivo-h"))} onChange={(e) => poner({ motivo: e.target.value })} />
                  <span id={id("motivo-h")} className="hint">Queda en los movimientos con tu usuario. No sale en el recibo.</span>
                </div>
              )}
            </div>
            {cierre && <p className="eg-aviso" role="status"><Icono nombre="triangle-alert" /><span>{ahorroCerrado(cierre)}{sinPlazo && " Hasta entonces solo la registra Contabilidad."}</span></p>}
            <EntraA cajas={cajas} tipo="ahorro" moneda={f.moneda} valor={caja} fijo={!editable} onChange={(c) => poner({ caja: c })} />
            <PieEnvio envio={envio} boton={importe ? `Registrar ahorro de ${monto(importe / 100, moneda)}` : "Registrar ahorro"} bloqueado={sinPlazo} />
          </form>
        )}
      </div>

      <div className="sec-head"><h2 id="ah-hoy" className="sec">Ahorros de hoy</h2><AjustarImpresion /></div>
      {!hoy && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los ahorros de hoy. <button type="button" className="enlace" onClick={() => ir.refresh()}>Volver a leer</button></span></p>}
      {imp.error && fase !== "hecho" && <p className="err" role="alert">{imp.error}</p>}
      {hoy && (
        <div className="recent" role="region" aria-labelledby="ah-hoy" tabIndex={0}>
          <table className="tbl" aria-labelledby="ah-hoy">
            <thead><tr><th scope="col">N.º</th><th scope="col">Socio</th><th scope="col">Placa</th><th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
            <tbody>
              {hoy.length === 0 && <tr><td colSpan={5} className="vacio">Todavía no se registró ningún ahorro hoy.</td></tr>}
              {hoy.map((r) => (
                <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                  <td className="num">{numero(r.serie, r.numero)}{r.anulado && <span className="tag-void">Anulado</span>}</td>
                  <td className="cut" title={r.persona ?? undefined}>{r.persona ?? "—"}</td>
                  <td className="num">{r.placa ? formatearPlaca(r.placa) : ""}</td>
                  <td className="num">{monto(r.total, r.moneda)}</td>
                  <td>
                    <BotonReimprimir recibo={numero(r.serie, r.numero)} disabled={imp.imprimiendo} onClick={() => void imp.imprimir(r.operacion_id)} />
                    {escribe(rol) && !r.anulado && <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${numero(r.serie, r.numero)}`} onClick={() => setAnular(r.operacion_id)}>Anular</button>}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)} alAnular={() => ir.refresh()} />
      {imp.hoja}
    </>
  );
}
