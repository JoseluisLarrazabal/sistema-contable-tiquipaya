"use client";

import { useRef, useState } from "react";
import { flushSync } from "react-dom";
import { useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { RecibosImpresos, useAjuste } from "@/components/recibos-impresos";
import { salir } from "@/lib/acciones-sesion";
import { aCentavos, formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { validarEgreso, VACIA, type EntradaEgreso, type RetencionEntrada } from "@/lib/egresos-entrada";
import type { ReciboImpreso } from "@/lib/impresion";
import { imprimirRecibos } from "../cobrar/acciones";
import { registrarEgreso, type Egreso, type Previo } from "./acciones";

export type Caja = { codigo: string; nombre: string; saldo: number };
export type Concepto = { codigo: string; nombre: string; fondo: string | null };
export type Fondo = { codigo: string; nombre: string };
export type Fila = { operacion_id: string; serie: string; numero: number; beneficiario: string | null; concepto: string; total: number | string; anulado: boolean; created_at: string };

// pendiente: la respuesta se perdió y no sabemos si el servidor registró el egreso; la clave se conserva y todo queda bloqueado (igual que /cobrar).
type Fase = "edicion" | "enviando" | "pendiente" | "hecho";
type Falla = { texto: string; campo?: string; sesion?: boolean };

const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });
const numero = (n: number) => String(n).padStart(6, "0");
const FILA_RET: RetencionEntrada = { cuenta: "", base: "", importe: "", respaldo: "" };

export function Egresos({ cajas, conceptos, fondos, lista }: { cajas: Caja[]; conceptos: Concepto[]; fondos: Fondo[]; lista: Fila[] }) {
  const router = useRouter();
  const [f, setF] = useState<EntradaEgreso>({ ...VACIA, caja: cajas[0]?.codigo ?? "" });
  const [modo, setModo] = useState<"libre" | "persona">("libre");
  const [persona, setPersona] = useState<{ nombre: string } | null>(null);
  const [retAbierto, setRetAbierto] = useState(false);
  const [fase, setFase] = useState<Fase>("edicion");
  const [falla, setFalla] = useState<Falla | null>(null);
  const [dup, setDup] = useState<Previo | null>(null);
  const [hecho, setHecho] = useState<Egreso | null>(null);
  const [paraImprimir, setParaImprimir] = useState<ReciboImpreso[] | null>(null);
  const [imprimiendo, setImprimiendo] = useState(false);
  const [errImp, setErrImp] = useState("");
  const [ajuste] = useAjuste();
  const clave = useRef<string | null>(null); // una por egreso pretendido: se conserva en los reintentos y se renueva si cambia algo
  const enVuelo = useRef(false);
  const aceptado = useRef(false);
  const buscador = useRef<ControlBusqueda>(null);

  const caja = cajas.find((c) => c.codigo === f.caja);
  const saldo = caja ? aCentavos(caja.saldo) : 0;
  const v = validarEgreso(f);
  const neto = v.ok ? v.neto : parsearMonto(f.importe);
  const falta = neto !== null && neto > saldo;
  const editable = fase === "edicion";
  const bloqueado = fase === "enviando" || fase === "pendiente";

  function poner(cambio: Partial<EntradaEgreso>) {
    clave.current = null; // otros datos = otro egreso
    setFalla(null);
    setDup(null);
    setF((a) => ({ ...a, ...cambio }));
  }

  function elegirConcepto(codigo: string) {
    poner({ concepto: codigo, fondo: conceptos.find((c) => c.codigo === codigo)?.fondo ?? "" });
  }

  function cambiarRetencion(i: number, c: Partial<RetencionEntrada>) {
    poner({ retenciones: f.retenciones.map((r, j) => (j === i ? { ...r, ...c } : r)) });
  }

  function enfocar(campo?: string) {
    if (campo === "beneficiario" && modo === "persona") return buscador.current?.enfocar();
    if (campo === "retenciones") return setRetAbierto(true);
    if (campo) document.getElementById(`eg-${campo}`)?.focus();
  }

  async function enviar(aceptar: boolean) {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    const val = validarEgreso(f);
    if (!val.ok) {
      setFalla({ texto: val.error, campo: val.campo });
      enfocar(val.campo);
      return;
    }
    enVuelo.current = true;
    aceptado.current = aceptar;
    setFase("enviando");
    setFalla(null);
    setDup(null);
    clave.current ??= crypto.randomUUID();
    let r;
    try {
      r = await registrarEgreso(clave.current, f, aceptar);
    } catch {
      enVuelo.current = false;
      return pendiente("No hay respuesta del servidor.");
    }
    enVuelo.current = false;
    if (r.ok) {
      setHecho(r.egreso);
      setFase("hecho");
      router.refresh(); // saldo de la caja y lista de hoy
      return;
    }
    if (r.motivo === "servicio") return pendiente("El servicio no respondió.");
    setFase("edicion");
    if (r.motivo === "duplicado") setDup(r.previo);
    else if (r.motivo === "sesion") setFalla({ texto: "Tu sesión terminó o tu cuenta ya no tiene acceso.", sesion: true });
    else setFalla({ texto: r.mensaje ?? "No se pudo registrar el egreso.", campo: r.motivo === "entrada" ? r.campo : undefined });
    if (r.motivo === "negocio") router.refresh(); // el saldo pudo cambiar en otro puesto
  }

  function pendiente(texto: string) {
    setFase("pendiente");
    setFalla({ texto: `${texto} El egreso puede haberse registrado.` });
    router.refresh();
  }

  function descartar() {
    clave.current = null;
    setFalla(null);
    setFase("edicion");
  }

  function nuevo() {
    clave.current = null;
    setHecho(null);
    setFalla(null);
    setErrImp("");
    setF({ ...VACIA, caja: f.caja });
    setModo("libre");
    setPersona(null);
    setRetAbierto(false);
    setFase("edicion");
    buscador.current?.limpiar();
    document.getElementById("eg-concepto")?.focus();
  }

  // Igual que /cobrar: se registra en el servidor antes de abrir el diálogo; si se cancela, la siguiente impresión sale como COPIA.
  async function imprimir(id: string) {
    if (imprimiendo) return;
    setImprimiendo(true);
    setErrImp("");
    try {
      const r = await imprimirRecibos({ operaciones: [id] });
      if (!r.ok) {
        setErrImp(r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : r.motivo === "negocio" ? (r.mensaje ?? "No se pudo imprimir.") : "No se pudo preparar la impresión. Vuelve a intentarlo.");
        return;
      }
      try {
        flushSync(() => setParaImprimir(r.recibos));
        window.addEventListener("afterprint", () => setParaImprimir(null), { once: true });
        window.print();
      } catch {
        setParaImprimir(null);
        setErrImp("No se pudo abrir la impresión. Revisa la impresora y vuelve a intentarlo.");
      }
    } catch {
      setErrImp("No hay conexión con el servidor. Revisa la red y vuelve a intentarlo.");
    } finally {
      setImprimiendo(false);
    }
  }

  const err = (campo: string) => falla?.campo === campo || undefined;
  const sinCajas = cajas.length === 0;

  return (
    <div className="eg">
      <form id="eg-form" className="eg-form frm" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(false); }}>
        {sinCajas && <p className="err" role="alert"><Icono nombre="circle-alert" />No hay una caja de ingresos en bolivianos configurada.</p>}
        <div className="frm-campos eg-fila4">
          <div className="field">
            <label htmlFor="eg-caja">Caja</label>
            <select id="eg-caja" name="caja" className="input" value={f.caja} disabled={!editable} aria-invalid={err("caja")} onChange={(e) => poner({ caja: e.target.value })}>
              {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
            </select>
          </div>
          <div className="field">
            <label htmlFor="eg-concepto">Concepto</label>
            <select id="eg-concepto" name="concepto" className="input" value={f.concepto} disabled={!editable} aria-invalid={err("concepto")} onChange={(e) => elegirConcepto(e.target.value)}>
              <option value="">Elige el concepto</option>
              {conceptos.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
            </select>
          </div>
          <div className="field">
            <label htmlFor="eg-importe">Importe (Bs)</label>
            <input id="eg-importe" name="importe" className="input num" inputMode="decimal" autoComplete="off" value={f.importe} readOnly={!editable} aria-invalid={err("importe")}
              aria-describedby="eg-importe-h" onChange={(e) => poner({ importe: e.target.value })} />
            <span id="eg-importe-h" className="hint">Bruto, antes de retenciones.</span>
          </div>
          <div className="field">
            <label htmlFor="eg-fondo">Fondo</label>
            <select id="eg-fondo" name="fondo" className="input" value={f.fondo} disabled={!editable} aria-invalid={err("fondo")} onChange={(e) => poner({ fondo: e.target.value })}>
              <option value="">Sin fondo</option>
              {fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
            </select>
            <span className="hint">Por defecto, el del concepto.</span>
          </div>
        </div>

        <fieldset className="eg-ben" disabled={!editable}>
          <legend>Beneficiario</legend>
          <div className="eg-modo" role="radiogroup" aria-label="Tipo de beneficiario">
            <label><input type="radio" name="eg-modo" checked={modo === "libre"} onChange={() => { setModo("libre"); poner({ persona: "" }); setPersona(null); buscador.current?.limpiar(); }} />Un nombre</label>
            <label><input type="radio" name="eg-modo" checked={modo === "persona"} onChange={() => { setModo("persona"); poner({ beneficiario: "" }); }} />Persona registrada</label>
          </div>
          {modo === "libre" ? (
            <div className="field">
              <label htmlFor="eg-beneficiario" className="sr">Nombre del beneficiario</label>
              <input id="eg-beneficiario" name="beneficiario" className="input" autoComplete="off" maxLength={200} value={f.beneficiario} aria-invalid={err("beneficiario")}
                placeholder="Quién recibe el pago, por ejemplo el servicio de tiqueo" onChange={(e) => poner({ beneficiario: e.target.value })} />
            </div>
          ) : null}
          <div className="picker" hidden={modo !== "persona"}>
            <CajaBusqueda ref={buscador} etiqueta="Buscar persona" placeholder="Nombre, documento o código" unaPorPersona ocupado={!editable}
              alElegir={(x) => { poner({ persona: x.persona_id }); setPersona({ nombre: x.nombre }); }}
              alEditar={() => { poner({ persona: "" }); setPersona(null); }} />
            <p className="hint" role="status">{persona ? `Pago a ${persona.nombre}.` : "Elige a la persona de la lista."}</p>
          </div>
          {falla?.campo === "beneficiario" && <p className="err" role="alert">{falla.texto}</p>}
        </fieldset>

        <div className="frm-campos">
          <div className="field">
            <label htmlFor="eg-glosa">Glosa</label>
            <textarea id="eg-glosa" name="glosa" className="input eg-glosa" rows={3} maxLength={500} value={f.glosa} readOnly={!editable} aria-invalid={err("glosa")}
              aria-describedby="eg-glosa-h" onChange={(e) => poner({ glosa: e.target.value })} />
            <span id="eg-glosa-h" className="hint">El motivo del pago, como saldrá en el comprobante.</span>
          </div>
          <div className="field">
            <label htmlFor="eg-respaldo">Respaldo</label>
            <input id="eg-respaldo" name="respaldo" className="input" autoComplete="off" maxLength={200} value={f.respaldo} readOnly={!editable} aria-invalid={err("respaldo")}
              aria-describedby="eg-respaldo-h" onChange={(e) => poner({ respaldo: e.target.value })} />
            <span id="eg-respaldo-h" className="hint">Número de factura o recibo. Si no hay, escribe «sin respaldo».</span>
          </div>
        </div>
        {(falla?.campo === "glosa" || falla?.campo === "respaldo" || falla?.campo === "importe" || falla?.campo === "concepto" || falla?.campo === "caja") && <p className="err" role="alert">{falla.texto}</p>}

        <details className="acc" open={retAbierto} onToggle={(e) => setRetAbierto(e.currentTarget.open)}>
          <summary>Retenciones{f.retenciones.length ? ` (${f.retenciones.length})` : " (opcional)"}</summary>
          <div className="eg-rets">
            <p className="hint">Solo si el pago lleva retenciones. La cuenta la indica la contadora.</p>
            {f.retenciones.map((r, i) => (
              <div className="eg-ret" key={i} role="group" aria-label={`Retención ${i + 1}`}>
                <div className="field"><label htmlFor={`eg-r${i}c`}>Cuenta</label>
                  <input id={`eg-r${i}c`} className="input num" autoComplete="off" value={r.cuenta} readOnly={!editable} onChange={(e) => cambiarRetencion(i, { cuenta: e.target.value })} /></div>
                <div className="field"><label htmlFor={`eg-r${i}b`}>Base (Bs)</label>
                  <input id={`eg-r${i}b`} className="input num" inputMode="decimal" autoComplete="off" value={r.base} readOnly={!editable} onChange={(e) => cambiarRetencion(i, { base: e.target.value })} /></div>
                <div className="field"><label htmlFor={`eg-r${i}i`}>Importe (Bs)</label>
                  <input id={`eg-r${i}i`} className="input num" inputMode="decimal" autoComplete="off" value={r.importe} readOnly={!editable} onChange={(e) => cambiarRetencion(i, { importe: e.target.value })} /></div>
                <div className="field"><label htmlFor={`eg-r${i}r`}>Respaldo</label>
                  <input id={`eg-r${i}r`} className="input" autoComplete="off" value={r.respaldo} readOnly={!editable} onChange={(e) => cambiarRetencion(i, { respaldo: e.target.value })} /></div>
                <button type="button" className="enlace" disabled={!editable} aria-label={`Quitar la retención ${i + 1}`} onClick={() => poner({ retenciones: f.retenciones.filter((_, j) => j !== i) })}>Quitar</button>
              </div>
            ))}
            <button type="button" className="btn eg-agregar" disabled={!editable || f.retenciones.length >= 10} onClick={() => poner({ retenciones: [...f.retenciones, { ...FILA_RET }] })}>Agregar retención</button>
            {falla?.campo === "retenciones" && <p className="err" role="alert">{falla.texto}</p>}
          </div>
        </details>
      </form>

      <aside className="s-panel panel" aria-label="Egreso">
        {fase === "hecho" && hecho ? (
          <div role="status">
            <div className="ok-band"><Icono nombre="check" /><h2>Egreso registrado</h2></div>
            <div className="panel-body">
              <dl className="rcpt" aria-label="Comprobante emitido">
                <dt>{hecho.serie} {numero(hecho.numero)}</dt>
                <dd className="d">{caja?.nombre}</dd>
                <dd className="a">{formatearBs(aCentavos(hecho.total))}</dd>
              </dl>
              <button type="button" className="btn" disabled={imprimiendo} onClick={() => void imprimir(hecho.operacion_id)}>
                {imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir comprobante"}</button>
              <p className="err" role="alert">{errImp}</p>
              <button type="button" className="btn btn-primary btn-big" autoFocus onClick={nuevo}>Nuevo egreso</button>
            </div>
          </div>
        ) : (
          <>
            <div className="panel-body">
              <dl className="lines" aria-label="Resumen del egreso">
                <dt>{caja ? `Saldo de ${caja.nombre}` : "Saldo de la caja"}</dt><dd>{caja ? formatearBs(saldo) : "—"}</dd>
                {v.ok && v.bruto !== v.neto && <><dt>Importe bruto</dt><dd>{formatearBs(v.bruto)}</dd><dt>Retenciones</dt><dd>−{formatearBs(v.bruto - v.neto)}</dd></>}
              </dl>
            </div>
            <div className="total"><span className="tl">Sale de la caja</span><span className="tv" aria-live="polite">{neto === null ? "—" : formatearBs(neto)}</span></div>
            <div className="panel-body">
              {neto !== null && caja && <p className={`eg-quedaria ${falta ? "bad" : ""}`}>{falta ? `Supera el saldo por ${formatearBs(neto - saldo)}.` : `Quedaría ${formatearBs(saldo - neto)} en la caja.`}</p>}
              {dup && (
                <div className="warn eg-dup" role="alert">
                  <Icono nombre="triangle-alert" />
                  <span>Hoy ya se registró <b className="num">{dup.serie} {numero(dup.numero)}</b> por <b className="num">{formatearBs(aCentavos(dup.total))}</b> a este beneficiario, con este concepto y en esta caja{dup.creado_por_email ? `, registrado por ${dup.creado_por_email}` : ""}. ¿Es otro pago?</span>
                  <button type="button" className="btn" onClick={() => void enviar(true)}>Registrar de todos modos</button>
                  <button type="button" className="enlace" onClick={() => setDup(null)}>Revisar los datos</button>
                </div>
              )}
              <div className="err" role="alert" id="eg-falla">
                {falla && !falla.campo && (
                  <>
                    <Icono nombre="circle-alert" />
                    <span>{falla.texto}</span>
                    {falla.sesion && <form action={salir}><button type="submit" className="enlace">Salir y entrar de nuevo</button></form>}
                  </>
                )}
              </div>
              {fase === "pendiente" ? (
                <div className="pend">
                  <p>Revisa Egresos de hoy: si el egreso aparece ahí, ya está registrado.</p>
                  <button type="button" className="btn btn-primary btn-big" aria-describedby="eg-falla" onClick={() => void enviar(aceptado.current)}>Reintentar</button>
                  <button type="button" className="btn" onClick={descartar}>Descartar</button>
                </div>
              ) : (
                <button type="submit" form="eg-form" className="btn btn-primary btn-big" disabled={sinCajas || fase === "enviando"} aria-describedby="eg-falla">
                  {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : neto !== null ? `Registrar egreso de ${formatearBs(neto)}` : "Registrar egreso"}
                </button>
              )}
              <p className="saving-note" role="status">{bloqueado && fase === "enviando" ? "Guardando el egreso, no cierres la página." : ""}</p>
            </div>
          </>
        )}
      </aside>

      <div className="eg-lista">
        <div className="sec-head"><h2 id="eg-hoy" className="sec">Egresos de hoy</h2></div>
        {errImp && fase !== "hecho" && <p className="err" role="alert">{errImp}</p>}
        <div className="recent" tabIndex={0} role="region" aria-label="Egresos de hoy">
          <table className="tbl" aria-labelledby="eg-hoy">
            <thead><tr><th scope="col">Hora</th><th scope="col">N.º</th><th scope="col">Beneficiario</th><th scope="col" className="col-rec">Concepto</th><th scope="col" className="num">Total Bs</th><th scope="col"><span className="sr">Reimprimir</span></th></tr></thead>
            <tbody>
              {lista.length === 0 ? <tr><td colSpan={6} className="vacio">Todavía no se registró ningún egreso hoy.</td></tr>
                : lista.map((r) => (
                  <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                    <td className="num">{hora(r.created_at)}</td>
                    <td className="num">{r.serie} {numero(r.numero)}{r.anulado && <span className="tag-void">Anulado</span>}</td>
                    <td className="cut" title={r.beneficiario ?? undefined}>{r.beneficiario ?? "—"}</td>
                    <td className="cut col-rec">{r.concepto}</td>
                    <td className="num">{formatearMonto(aCentavos(Number(r.total)))}</td>
                    <td><button type="button" className="enlace" disabled={imprimiendo} aria-label={`Reimprimir ${r.serie} ${numero(r.numero)}`} onClick={() => void imprimir(r.operacion_id)}>Reimprimir</button></td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
      </div>
      {paraImprimir && <RecibosImpresos recibos={paraImprimir} ajuste={ajuste} />}
    </div>
  );
}
