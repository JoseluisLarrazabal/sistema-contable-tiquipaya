"use client";

import { useEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { RecibosImpresos, useAjuste } from "@/components/recibos-impresos";
import { salir } from "@/lib/acciones-sesion";
import { aCentavos, formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { validarEgreso, VACIA, type EntradaEgreso } from "@/lib/egresos-entrada";
import type { ReciboImpreso } from "@/lib/impresion";
import { imprimirRecibos } from "../cobrar/acciones";
import { refrescarEgresos, registrarEgreso, type Egreso, type Previo } from "./acciones";

export type Caja = { codigo: string; nombre: string; saldo: number };
export type Concepto = { codigo: string; nombre: string; fondo: string | null };
export type Fondo = { codigo: string; nombre: string };
export type Fila = { operacion_id: string; serie: string; numero: number; beneficiario: string | null; concepto: string; total: number | string; anulado: boolean; created_at: string };

// pendiente: la respuesta se perdió y no sabemos si el servidor registró el egreso; la clave se conserva y todo queda bloqueado (igual que /cobrar).
type Fase = "edicion" | "enviando" | "pendiente" | "hecho";
type Falla = { texto: string; campo?: string; sesion?: boolean };

const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });
const numero = (n: number) => String(n).padStart(6, "0");

export function Egresos({ cajas: cajasIni, conceptos, fondos, lista: listaIni }: { cajas: Caja[]; conceptos: Concepto[]; fondos: Fondo[]; lista: Fila[] }) {
  // Saldos y lista viven en el estado y se releen con una acción, no con router.refresh(): si esa lectura falla, la pantalla (y la clave de un envío pendiente) no se pierde.
  const [cajas, setCajas] = useState(cajasIni);
  const [lista, setLista] = useState(listaIni);
  const [f, setF] = useState<EntradaEgreso>({ ...VACIA, caja: cajas[0]?.codigo ?? "" });
  const [modo, setModo] = useState<"libre" | "persona">("libre");
  const [persona, setPersona] = useState<{ nombre: string; codigo: string } | null>(null);
  const [fase, setFase] = useState<Fase>("edicion");
  const [falla, setFalla] = useState<Falla | null>(null);
  const [dup, setDup] = useState<Previo | null>(null);
  const [verificado, setVerificado] = useState<boolean | null>(null); // en «pendiente»: null = revisando, true = lista releída, false = no se pudo leer
  const [hecho, setHecho] = useState<Egreso | null>(null);
  const [paraImprimir, setParaImprimir] = useState<ReciboImpreso[] | null>(null);
  const [imprimiendo, setImprimiendo] = useState(false);
  const [errImp, setErrImp] = useState("");
  const [ajuste] = useAjuste();
  const clave = useRef<string | null>(null); // una por egreso pretendido: se conserva en los reintentos y se renueva si cambia algo
  const enVuelo = useRef(false);
  const aceptado = useRef(false);
  const buscador = useRef<ControlBusqueda>(null);
  const foco = useRef<string | null>(null); // id a enfocar después del próximo render (antes el campo puede seguir deshabilitado o no existir)

  const caja = cajas.find((c) => c.codigo === f.caja);
  const saldo = caja ? aCentavos(caja.saldo) : 0;
  const v = validarEgreso(f);
  const importe = v.ok ? v.importe : parsearMonto(f.importe);
  const falta = importe !== null && importe > saldo;
  // Si el concepto trae fondo, el registro lo usa aunque no se elija otro: por eso no se ofrece «Sin fondo» y lo que se ve es lo que se registra.
  const fondoConcepto = conceptos.find((c) => c.codigo === f.concepto)?.fondo ?? null;
  const fondoVigente = fondoConcepto !== null && fondos.some((x) => x.codigo === fondoConcepto);
  const editable = fase === "edicion";
  const bloqueado = fase === "enviando" || fase === "pendiente";

  function poner(cambio: Partial<EntradaEgreso>) {
    clave.current = null; // otros datos = otro egreso
    setFalla(null);
    setDup(null);
    setF((a) => ({ ...a, ...cambio }));
  }

  function elegirConcepto(codigo: string) {
    const fondo = conceptos.find((c) => c.codigo === codigo)?.fondo ?? "";
    poner({ concepto: codigo, fondo: fondos.some((x) => x.codigo === fondo) ? fondo : "" });
  }

  function pedirFoco(campo?: string) {
    foco.current = campo === "beneficiario" && modo === "persona" ? "buscador" : campo ? `eg-${campo}` : "eg-falla";
  }

  useEffect(() => {
    const id = foco.current;
    if (!id) return;
    if (id === "buscador") buscador.current?.enfocar();
    else {
      const el = document.getElementById(id) as HTMLInputElement | null;
      if (el?.disabled) return; // sigue deshabilitado: se reintenta en el próximo render
      el?.focus();
    }
    foco.current = null;
  });

  // Devuelve si se pudo leer. No toca el formulario ni la clave ni muestra errores.
  async function refrescar(): Promise<boolean> {
    try {
      const r = await refrescarEgresos();
      if (!r.ok) return false;
      setCajas(r.cajas);
      setLista(r.lista);
      return true;
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      return false;
    }
  }

  async function enviar(aceptar: boolean) {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    const val = validarEgreso(f);
    if (!val.ok) {
      setFalla({ texto: val.error, campo: val.campo });
      pedirFoco(val.campo);
      return;
    }
    if (fondoConcepto && !f.fondo) {
      setFalla({ texto: fondoVigente ? "Elige el fondo." : `El fondo ${fondoConcepto} de este concepto ya no está vigente. Elige otro fondo.`, campo: "fondo" });
      pedirFoco("fondo");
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
    } catch (e) {
      enVuelo.current = false;
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar, no es un corte de red
      return pendiente("No hay respuesta del servidor.");
    }
    enVuelo.current = false;
    if (r.ok) {
      setHecho(r.egreso);
      setFase("hecho");
      void refrescar(); // saldo de la caja y lista de hoy
      return;
    }
    if (r.motivo === "servicio") return pendiente("El servicio no respondió.");
    setFase("edicion");
    if (r.motivo === "duplicado") {
      setDup(r.previo);
      foco.current = "eg-dup";
    } else {
      const campo = r.motivo === "entrada" ? r.campo : undefined;
      if (r.motivo === "sesion") setFalla({ texto: "Tu sesión terminó o tu cuenta ya no tiene acceso.", sesion: true });
      else setFalla({ texto: r.mensaje ?? "No se pudo registrar el egreso.", campo });
      pedirFoco(campo);
    }
    if (r.motivo === "negocio") void refrescar(); // el saldo pudo cambiar en otro puesto
  }

  function pendiente(texto: string) {
    setFase("pendiente");
    setFalla({ texto: `${texto} El egreso puede haberse registrado.` });
    foco.current = "eg-reintentar";
    revisar();
  }

  // Relee la lista de hoy para que se vea si el egreso quedó registrado; «Descartar» solo se habilita si esa lectura funcionó.
  function revisar() {
    setVerificado(null);
    void refrescar().then(setVerificado);
  }

  function descartar() {
    clave.current = null;
    setFalla(null);
    setFase("edicion");
    foco.current = "eg-importe";
  }

  function nuevo() {
    clave.current = null;
    setHecho(null);
    setFalla(null);
    setErrImp("");
    setF({ ...VACIA, caja: f.caja });
    setModo("libre");
    setPersona(null);
    setFase("edicion");
    buscador.current?.limpiar();
    foco.current = "eg-concepto"; // el selector sigue deshabilitado hasta el próximo render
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
  // Ayuda del campo + su error cuando lo hay: el error se anuncia junto al control sin perder la ayuda.
  const desc = (campo: string, ayuda?: string, idErr = "eg-err") => [ayuda, err(campo) && idErr].filter(Boolean).join(" ") || undefined;
  const avisoFondo = fondoConcepto && !fondoVigente ? `El fondo ${fondoConcepto} de este concepto ya no está vigente. Elige otro fondo de la lista.` : null;
  const sinCajas = cajas.length === 0;

  return (
    <div className="eg">
      <form id="eg-form" className="eg-form frm" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(false); }}>
        {sinCajas && <p className="err" role="alert"><Icono nombre="circle-alert" />No hay una caja de ingresos en bolivianos configurada.</p>}
        <div className="frm-campos eg-fila4">
          <div className="field">
            <label htmlFor="eg-caja">Caja</label>
            <select id="eg-caja" name="caja" className="input" value={f.caja} disabled={!editable} aria-invalid={err("caja")} aria-describedby={desc("caja")} onChange={(e) => poner({ caja: e.target.value })}>
              {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
            </select>
          </div>
          <div className="field">
            <label htmlFor="eg-concepto">Concepto</label>
            <select id="eg-concepto" name="concepto" className="input" value={f.concepto} disabled={!editable} aria-invalid={err("concepto")} aria-describedby={desc("concepto")} onChange={(e) => elegirConcepto(e.target.value)}>
              <option value="">Elige el concepto</option>
              {conceptos.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
            </select>
          </div>
          <div className="field">
            <label htmlFor="eg-importe">Importe (Bs)</label>
            <input id="eg-importe" name="importe" className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={err("importe")}
              aria-describedby={desc("importe", "eg-importe-h")} onChange={(e) => poner({ importe: e.target.value })} />
            <span id="eg-importe-h" className="hint">Lo que sale de la caja. Mínimo 0,10.</span>
          </div>
          <div className="field">
            <label htmlFor="eg-fondo">Fondo</label>
            <select id="eg-fondo" name="fondo" className="input" value={f.fondo} disabled={!editable} aria-invalid={err("fondo") ?? (avisoFondo && !f.fondo ? true : undefined)} aria-describedby={desc("fondo", "eg-fondo-h")} onChange={(e) => poner({ fondo: e.target.value })}>
              {fondoConcepto ? (f.fondo ? null : <option value="">Elige un fondo</option>) : <option value="">Sin fondo</option>}
              {fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
            </select>
            <span id="eg-fondo-h" className={avisoFondo ? "hint hint-alerta" : "hint"}>{avisoFondo ?? (fondoConcepto ? "Fondo del concepto. Puedes cambiarlo." : "Este concepto no tiene fondo propio.")}</span>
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
              <input id="eg-beneficiario" name="beneficiario" className="input" autoComplete="off" maxLength={200} value={f.beneficiario} aria-invalid={err("beneficiario")} aria-describedby={desc("beneficiario", undefined, "eg-err-ben")}
                placeholder="Quién recibe el pago, por ejemplo el servicio de tiqueo" onChange={(e) => poner({ beneficiario: e.target.value })} />
            </div>
          ) : null}
          <div className="picker" hidden={modo !== "persona"}>
            <CajaBusqueda ref={buscador} etiqueta="Buscar persona" placeholder="Nombre, documento o código" unaPorPersona ocupado={!editable}
              alElegir={(x) => { poner({ persona: x.persona_id }); setPersona({ nombre: x.nombre, codigo: x.persona_codigo }); }}
              alEditar={() => { poner({ persona: "" }); setPersona(null); }} />
            <p className="hint" role="status">{persona ? `Pago a ${persona.nombre} · Cód. ${persona.codigo}.` : "Elige a la persona de la lista."}</p>
          </div>
          {falla?.campo === "beneficiario" && <p id="eg-err-ben" className="err" role="alert">{falla.texto}</p>}
        </fieldset>

        <div className="frm-campos">
          <div className="field">
            <label htmlFor="eg-glosa">Glosa</label>
            <textarea id="eg-glosa" name="glosa" className="input eg-glosa" rows={3} maxLength={500} value={f.glosa} readOnly={!editable} aria-invalid={err("glosa")}
              aria-describedby={desc("glosa", "eg-glosa-h")} onChange={(e) => poner({ glosa: e.target.value })} />
            <span id="eg-glosa-h" className="hint">El motivo del pago, como saldrá en el comprobante.</span>
          </div>
          <div className="field">
            <label htmlFor="eg-respaldo">Respaldo</label>
            <input id="eg-respaldo" name="respaldo" className="input" autoComplete="off" spellCheck={false} maxLength={200} value={f.respaldo} readOnly={!editable} aria-invalid={err("respaldo")}
              aria-describedby={desc("respaldo", "eg-respaldo-h")} onChange={(e) => poner({ respaldo: e.target.value })} />
            <span id="eg-respaldo-h" className="hint">Número de factura o recibo. Si no hay, escribe «sin respaldo».</span>
          </div>
        </div>
        {(falla?.campo === "glosa" || falla?.campo === "respaldo" || falla?.campo === "importe" || falla?.campo === "concepto" || falla?.campo === "caja" || falla?.campo === "fondo") && <p id="eg-err" className="err" role="alert">{falla.texto}</p>}
      </form>

      <aside className="s-panel panel" aria-label="Egreso">
        {fase === "hecho" && hecho ? (
          <div role="status">
            <div className={hecho.anulado ? "ok-band eg-anulado" : "ok-band"}>
              <Icono nombre={hecho.anulado ? "triangle-alert" : "check"} /><h2>{hecho.anulado ? "Este egreso está anulado" : "Egreso registrado"}</h2>
            </div>
            <div className="panel-body">
              {hecho.anulado && <p className="warn-txt">Se registró antes y después se anuló: ya no sale dinero de la caja. Si el pago sigue en pie, regístralo de nuevo con «Nuevo egreso».</p>}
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
              </dl>
            </div>
            <div className="total"><span className="tl">Sale de la caja</span><span className="tv" aria-live="polite">{importe === null ? "—" : formatearBs(importe)}</span></div>
            <div className="panel-body">
              {importe !== null && caja && <p className={`eg-quedaria ${falta ? "bad" : ""}`}>{falta ? `Supera el saldo por ${formatearBs(importe - saldo)}.` : `Quedaría ${formatearBs(saldo - importe)} en la caja.`}</p>}
              {dup && (
                <div className="warn eg-dup" role="alert" id="eg-dup" tabIndex={-1}>
                  <Icono nombre="triangle-alert" />
                  <span>Hoy ya se registró <b className="num">{dup.serie} {numero(dup.numero)}</b> por <b className="num">{formatearBs(aCentavos(dup.total))}</b> a este beneficiario, con este concepto y en esta caja{dup.creado_por_email ? `, registrado por ${dup.creado_por_email}` : ""}. ¿Es otro pago?</span>
                  <button type="button" className="btn" onClick={() => void enviar(true)}>Registrar de todos modos</button>
                  <button type="button" className="enlace" onClick={() => { setDup(null); foco.current = "eg-importe"; }}>Revisar los datos</button>
                </div>
              )}
              <div className="err" role="alert" id="eg-falla" tabIndex={-1}>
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
                  <p>{verificado === true ? "Revisa Egresos de hoy, más abajo: si el egreso aparece ahí, ya está registrado." : verificado === false ? "No se pudo revisar la lista de hoy. Puedes volver a revisarla o reintentar: con la misma clave no se duplica." : "Revisando la lista de hoy…"}</p>
                  <button type="button" id="eg-reintentar" className="btn btn-primary btn-big" aria-describedby="eg-falla" onClick={() => void enviar(aceptado.current)}>Reintentar</button>
                  <button type="button" className="btn" disabled={verificado !== true} onClick={descartar}>{verificado === true ? "Descartar" : verificado === false ? "Descartar (sin revisar)" : "Descartar (revisando…)"}</button>
                  {verificado === false && <button type="button" className="enlace" onClick={revisar}>Volver a revisar</button>}
                </div>
              ) : (
                <button type="submit" id="eg-registrar" form="eg-form" className="btn btn-primary btn-big" disabled={sinCajas || fase === "enviando"} aria-describedby="eg-falla">
                  {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : importe !== null ? `Registrar egreso de ${formatearBs(importe)}` : "Registrar egreso"}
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
                    <td className="num">{r.serie} {numero(r.numero)}</td>
                    <td className="cut" title={r.beneficiario ?? undefined}>
                      <div className="eg-celda"><span className="eg-nom">{r.beneficiario ?? "—"}</span>{r.anulado && <span className="tag-void">Anulado</span>}</div>
                    </td>
                    <td className="cut col-rec" title={r.concepto}>{r.concepto}</td>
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
