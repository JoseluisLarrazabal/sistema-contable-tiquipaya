"use client";

import { useEffect, useReducer, useRef, useState } from "react";
import { flushSync } from "react-dom";
import Link from "next/link";
import { unstable_rethrow, useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { AnularRecibos } from "@/components/anular-recibos";
import { TraspasoImpreso } from "@/components/traspaso-impreso";
import { imprimirComo } from "@/lib/imprimir";
import { salir } from "@/lib/acciones-sesion";
import { aCentavos, formatearMonto, parsearMonto } from "@/lib/dinero";
import { INICIAL, siguiente } from "@/lib/envio-estado";
import { almacenDeSesion, borrarPendiente, guardarPendiente, leerPendiente } from "@/lib/envio-pendiente";
import { MONEDA_TEXTO, TRASPASO_VACIO, destinos, modoDe, origenes, rutaTraspasos, type ModoTraspaso, tasaReal, tasaTexto, tasaDe, validarTraspaso, type EntradaTraspaso, type Moneda } from "@/lib/tesoreria-entrada";
import { consultarTraspaso, leerTraspasos, registrarTraspaso, type Traspaso } from "./acciones";
import type { CajaSaldo, Fila, Tasa } from "./datos";

// Las fases y sus transiciones viven en src/lib/envio-estado.ts (puro y probado). pendiente: la respuesta se perdió y no sabemos si el servidor
// registró el traspaso; la clave se conserva (también en sessionStorage, para sobrevivir a una recarga) hasta preguntar al servidor por ella.
const LLAVE = "traspaso-pendiente";
const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });
const numero = (n: number) => String(n).padStart(6, "0");
const monto = (v: number | string, moneda: Moneda) => `${MONEDA_TEXTO[moneda]} ${formatearMonto(aCentavos(Number(v)))}`;

type Datos = { cajas: CajaSaldo[]; lista: Fila[]; tasa: Tasa };
type Confirmar = { tc: number; tc_real: number; desvio: number };

export function Traspasos({ modo, org, usuario, soloLectura, inicial }: { modo: ModoTraspaso; org: string; usuario: string; soloLectura: boolean; inicial: Datos | null }) {
  const ir = useRouter();
  // Todo lo que viene del servidor vive en el estado y se relee con una acción, no con router.refresh(): si esa lectura falla, la pantalla (y la clave de un envío pendiente) no se pierde.
  const [datos, setDatos] = useState<Datos>(inicial ?? { cajas: [], lista: [], tasa: { fecha: "", valor: null, ultima: null } });
  const { cajas, lista, tasa } = datos;
  const [leido, setLeido] = useState(inicial !== null); // false = la última lectura falló: lo que se ve puede estar desfasado
  const [f, setF] = useState<EntradaTraspaso>(TRASPASO_VACIO);
  const [conf, setConf] = useState<Confirmar | null>(null); // la tasa real se aleja de la contable: se pide confirmar antes de registrar
  const [est, dispatch] = useReducer(siguiente, INICIAL);
  const fase = est.fase;
  const falla = est.fase === "edicion" || est.fase === "pendiente" ? est.falla : null;
  const consulta = est.fase === "pendiente" ? est.consulta : null;
  const hecho = est.fase === "hecho" ? est.hecho : null;
  const [anular, setAnular] = useState<string | null>(null); // operación del traspaso que se anula
  const clave = useRef<string | null>(null); // una por traspaso pretendido: se conserva en los reintentos y se renueva si cambia algo
  const enVuelo = useRef(false);
  const aceptado = useRef(false);
  const foco = useRef<string | null>(null); // id a enfocar después del próximo render
  const editable = est.fase === "edicion";
  const [paraImprimir, setParaImprimir] = useState<Fila | null>(null);
  // Solo una entrega de efectivo lleva constancia firmada: con un banco, el respaldo es su boleta.
  const conConstancia = (r: Fila) => !r.anulado && modoDe(r, cajas) === "cajas";
  // Cada pantalla lista lo suyo; lo que no se puede clasificar (y el banco a banco de antes) queda en «Traspaso».
  const suyas = lista.filter((r) => (modoDe(r, cajas) ?? "banco") === modo);
  const otras = lista.length - suyas.length;
  const [imprimiendo, setImprimiendo] = useState(false);
  const [errImp, setErrImp] = useState("");
  async function imprimir(r: Fila) {
    setImprimiendo(true);
    setErrImp("");
    try {
      flushSync(() => setParaImprimir(r));
      window.addEventListener("afterprint", () => setParaImprimir(null), { once: true });
      await imprimirComo("documento");
    } catch {
      setParaImprimir(null);
      setErrImp("No se pudo abrir la impresión. Revisa la impresora y vuelve a intentarlo.");
    } finally {
      setImprimiendo(false);
    }
  }

  const origen = cajas.find((c) => c.codigo === f.origen);
  const destino = cajas.find((c) => c.codigo === f.destino);
  const cambio = !!origen && !!destino && origen.moneda !== destino.moneda;
  const importe = parsearMonto(f.importe);
  const recibido = parsearMonto(f.recibido);
  const real = origen && destino ? tasaReal(origen.moneda, destino.moneda, importe, recibido) : null;
  const conBanco = origen?.tipo === "banco" || destino?.tipo === "banco";
  const conDolares = origen?.moneda === "USD" || destino?.moneda === "USD";
  // Sin tasa de hoy no hay traspasos en dólares. Si la lectura falló no se bloquea: la base lo rechaza con su propio mensaje.
  const faltaTasa = conDolares && leido && tasa.valor === null;
  const saldo = origen ? aCentavos(origen.saldo) : 0;
  const falta = importe !== null && !!origen && importe > saldo;
  const v = validarTraspaso(f, cajas);

  function poner(c: Partial<EntradaTraspaso>) {
    clave.current = null; // otros datos = otro traspaso
    setConf(null);
    dispatch({ t: "edita" });
    setF((a) => ({ ...a, ...c }));
  }

  function pedirFoco(campo?: string) {
    foco.current = campo ? `tr-${campo}` : "tr-falla";
  }

  useEffect(() => {
    const id = foco.current;
    if (!id) return;
    const el = document.getElementById(id) as HTMLInputElement | null;
    if (el?.disabled) return; // sigue deshabilitado: se reintenta en el próximo render
    el?.focus();
    foco.current = null;
  });

  // Devuelve lo leído, o null si no se pudo. No toca el formulario ni la clave ni muestra errores: solo marca la lectura como desfasada.
  async function refrescar(): Promise<Datos | null> {
    try {
      const r = await leerTraspasos();
      if (!r.ok) {
        setLeido(false);
        return null;
      }
      setDatos({ cajas: r.cajas, lista: r.lista, tasa: r.tasa });
      setLeido(true);
      return r;
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      setLeido(false);
      return null;
    }
  }

  async function enviar(confirmar: boolean) {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    const val = validarTraspaso(f, cajas);
    if (!val.ok) {
      // Pendiente: los campos están bloqueados, el error se dice junto al botón. Sin las cajas leídas, el motivo es ese.
      const campo = fase === "pendiente" ? undefined : val.campo;
      dispatch({ t: "falla", falla: { texto: cajas.length ? val.error : "No se pudieron leer las cajas. Usa «Volver a leer» y reintenta.", campo } });
      pedirFoco(campo);
      return;
    }
    if (faltaTasa) return;
    const desdePendiente = fase === "pendiente";
    enVuelo.current = true;
    aceptado.current = confirmar;
    setConf(null);
    dispatch({ t: "envia" });
    clave.current ??= crypto.randomUUID();
    // Antes de enviar: si la respuesta se pierde y la pestaña se recarga, la clave sigue disponible para preguntar por ella.
    guardarPendiente(almacenDeSesion(), LLAVE, { usuario, clave: clave.current, entrada: f, aceptado: confirmar, persona: null });
    let r;
    try {
      r = await registrarTraspaso(clave.current, f, confirmar);
    } catch (e) {
      enVuelo.current = false;
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar, no es un corte de red
      return sinRespuesta("No hay respuesta del servidor.");
    }
    enVuelo.current = false;
    if (r.ok) return registrado(r.traspaso);
    if (r.motivo === "confirmar") {
      // No se registró nada: la clave sigue valiendo para el reintento con la confirmación.
      borrarPendiente(almacenDeSesion(), LLAVE);
      setConf({ tc: r.tc, tc_real: r.tc_real, desvio: r.desvio });
      dispatch({ t: "rechazado", falla: { texto: "La tasa de este cambio se aleja de la tasa contable. Revisa los importes o confirma que son correctos." } });
      foco.current = "tr-confirmar";
      return;
    }
    if (r.motivo === "servicio") return sinRespuesta("El servicio no respondió.");
    if (desdePendiente && (r.motivo === "sesion" || r.motivo === "permiso")) {
      // El envío anterior pudo haberse registrado: no se descarta nada; se vuelve a entrar y la pantalla lo comprueba con la misma clave.
      dispatch({ t: "sin_respuesta", falla: { texto: r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso. El traspaso puede haberse registrado: al volver a entrar, esta pantalla lo comprueba." : "Tu cuenta ya no tiene permiso para hacer traspasos. Puede haberse registrado: entra con otra cuenta o pide permiso, y esta pantalla lo comprueba.", sesion: true } });
      dispatch({ t: "consulta", consulta: "entrar" });
      return;
    }
    borrarPendiente(almacenDeSesion(), LLAVE); // el servidor respondió: este envío no se registró
    if (r.motivo === "sesion") dispatch({ t: "rechazado", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso.", sesion: true } });
    else {
      const campo = r.motivo === "entrada" ? r.campo : undefined;
      dispatch({ t: "rechazado", falla: { texto: r.mensaje ?? "No se pudo registrar el traspaso.", campo } });
      pedirFoco(campo);
    }
    if (r.motivo === "negocio" || r.motivo === "sin_tasa") void refrescar(); // el saldo o la tasa pudieron cambiar en otro puesto
  }

  function registrado(t: Pick<Traspaso, "operacion_id" | "serie" | "numero" | "total" | "anulado">) {
    borrarPendiente(almacenDeSesion(), LLAVE);
    dispatch({ t: "registrado", hecho: t });
    void refrescar(); // saldos y lista de hoy
  }

  function sinRespuesta(texto: string) {
    dispatch({ t: "sin_respuesta", falla: { texto: `${texto} El traspaso puede haberse registrado.` } });
    foco.current = "tr-reintentar";
    void consultar();
  }

  // Pregunta al servidor por la clave (espera si el envío sigue en curso). Solo «no registrado» permite descartar: sin respuesta no se sabe nada.
  async function consultar() {
    if (!clave.current) return;
    dispatch({ t: "consultando" });
    try {
      const r = await consultarTraspaso(clave.current);
      if (!r.ok) {
        if (r.motivo === "sesion") dispatch({ t: "consulta", consulta: "entrar", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso. El traspaso puede haberse registrado: al volver a entrar, esta pantalla lo comprueba.", sesion: true } });
        else dispatch({ t: "consulta", consulta: "sin_respuesta" });
      } else if (r.traspaso) registrado(r.traspaso);
      else dispatch({ t: "consulta", consulta: "no_registrado" });
    } catch (e) {
      unstable_rethrow(e);
      dispatch({ t: "consulta", consulta: "sin_respuesta" });
    }
  }

  function descartar() {
    borrarPendiente(almacenDeSesion(), LLAVE);
    clave.current = null;
    dispatch({ t: "descarta" });
    foco.current = "tr-importe";
  }

  function nuevo() {
    borrarPendiente(almacenDeSesion(), LLAVE);
    clave.current = null;
    setConf(null);
    dispatch({ t: "nuevo" });
    setF(TRASPASO_VACIO);
    foco.current = "tr-origen"; // el selector sigue deshabilitado hasta el próximo render
  }

  // Al montar (y cuando Next vuelve a mostrar esta pantalla oculta): datos frescos; con un envío sin respuesta, a preguntar por su clave; y si la pantalla
  // es nueva y quedó un envío guardado de este usuario, se restaura.
  /* eslint-disable react-hooks/set-state-in-effect -- sessionStorage solo existe en el navegador: no se puede leer al renderizar sin romper la hidratación */
  useEffect(() => {
    void refrescar();
    if (soloLectura) return; // quien solo mira no tiene formulario: un envío guardado de cuando escribía no se restaura ni se consulta
    if (est.fase === "pendiente") {
      void consultar();
      return;
    }
    if (clave.current) return; // un envío en curso o un traspaso ya hecho en esta pantalla
    const p = leerPendiente(almacenDeSesion(), LLAVE, usuario, TRASPASO_VACIO);
    if (!p) return;
    const suyo = modoDe(p.entrada, cajas);
    if (suyo && suyo !== modo) { ir.replace(rutaTraspasos(suyo)); return; } // se recupera en la pantalla que le toca
    clave.current = p.clave;
    aceptado.current = p.aceptado;
    setF(p.entrada);
    dispatch({ t: "restaura", falla: { texto: "Esta pantalla se cerró o se recargó mientras se guardaba un traspaso. Se comprueba si quedó registrado." } });
    foco.current = "tr-reintentar";
    void consultar();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  /* eslint-enable react-hooks/set-state-in-effect */

  // Un envío restaurado sin haber leído las cajas no sabe de qué pantalla es: al llegar, se va a la suya (aquí el destino quedaría puesto y oculto).
  useEffect(() => {
    const suyo = modoDe(f, cajas);
    if (suyo && suyo !== modo) ir.replace(rutaTraspasos(suyo));
  }, [cajas]); // eslint-disable-line react-hooks/exhaustive-deps

  const err = (campo: string) => falla?.campo === campo || undefined;
  const desc = (campo: string, ayuda?: string) => [ayuda, err(campo) && "tr-err"].filter(Boolean).join(" ") || undefined;
  const opcion = (c: CajaSaldo) => <option key={c.codigo} value={c.codigo}>{c.nombre} · {monto(c.saldo, c.moneda)}</option>;
  const selector = (id: "origen" | "destino", etiqueta: string) => {
    const ofrecidas = id === "origen" ? origenes(cajas, modo) : destinos(cajas, modo, origen);
    const efectivo = ofrecidas.filter((c) => c.tipo !== "banco"), bancos = ofrecidas.filter((c) => c.tipo === "banco");
    // Al cambiar el origen, el destino que ya no se ofrece se suelta.
    const cambiar = (v: string) => poner(id === "origen" && destino && !destinos(cajas, modo, cajas.find((c) => c.codigo === v)).includes(destino) ? { origen: v, destino: "" } : { [id]: v });
    return (
    <div className="field">
      <label htmlFor={`tr-${id}`}>{etiqueta}</label>
      <select id={`tr-${id}`} name={id} className="input" value={f[id]} disabled={!editable} aria-invalid={err(id)} aria-describedby={desc(id)} onChange={(e) => cambiar(e.target.value)}>
        <option value="">{modo === "cajas" || (ofrecidas.length > 0 && bancos.length === 0) ? "Elige la caja" : efectivo.length === 0 && ofrecidas.length > 0 ? "Elige el banco" : "Elige la caja o el banco"}</option>
        {efectivo.length > 0 && <optgroup label="Efectivo">{efectivo.map(opcion)}</optgroup>}
        {bancos.length > 0 && <optgroup label="Bancos">{bancos.map(opcion)}</optgroup>}
      </select>
    </div>
    );
  };

  return (
    <>
    <nav className="rep-tabs" aria-label="Tipo de traspaso">
      {([["banco", "Caja y banco"], ["cajas", "Entre cajas"]] as const).map(([m, texto]) => <Link key={m} href={rutaTraspasos(m)} aria-current={m === modo ? "page" : undefined}>{texto}</Link>)}
    </nav>
    <div className={soloLectura ? "eg eg-lectura" : "eg eg-ancha"}>
      {!soloLectura && (
        <>
          <form id="tr-form" className="eg-form frm" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(false); }}>
            <p className="hint">{modo === "cajas" ? "Entrega efectivo de una caja a otra, o cambia bolivianos por dólares entre cajas. El ahorro es dinero de los socios: solo va entre cajas de ahorro."
              : "Depositar de una caja al banco o sacar del banco a una caja. El ahorro es dinero de los socios: solo va entre cajas de ahorro y el banco de ahorros."}</p>
            <div className="frm-campos eg-fila4">
              {selector("origen", "Sale de")}
              {selector("destino", "Llega a")}
              <div className="field">
                <label htmlFor="tr-importe">Importe que sale{origen ? ` (${MONEDA_TEXTO[origen.moneda]})` : ""}</label>
                <input id="tr-importe" name="importe" className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={err("importe")}
                  aria-describedby={desc("importe", "tr-importe-h")} onChange={(e) => poner({ importe: e.target.value })} />
                <span id="tr-importe-h" className="hint">Lo que sale de la caja de origen. Mínimo 0,10.</span>
              </div>
              {cambio && destino && (
                <div className="field">
                  <label htmlFor="tr-recibido">Importe que llega ({MONEDA_TEXTO[destino.moneda]})</label>
                  <input id="tr-recibido" name="recibido" className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.recibido} readOnly={!editable} aria-invalid={err("recibido")}
                    aria-describedby={desc("recibido", "tr-recibido-h")} onChange={(e) => poner({ recibido: e.target.value })} />
                  <span id="tr-recibido-h" className="hint">{real !== null ? `Tasa real de este cambio: ${tasaTexto(real)} Bs por dólar.` : "Lo que realmente se recibe por el cambio."}</span>
                </div>
              )}
            </div>
            <div className="frm-campos">
              <div className="field">
                <label htmlFor="tr-referencia">Referencia{conBanco ? "" : " (opcional)"}</label>
                <input id="tr-referencia" name="referencia" className="input" autoComplete="off" spellCheck={false} maxLength={200} value={f.referencia} readOnly={!editable} aria-invalid={err("referencia")}
                  aria-describedby={desc("referencia", "tr-referencia-h")} onChange={(e) => poner({ referencia: e.target.value })} />
                <span id="tr-referencia-h" className="hint">{conBanco ? "Número de la boleta de depósito o de la transferencia del banco." : "Si hay un papel de respaldo, su número."}</span>
              </div>
              <div className="field">
                <label htmlFor="tr-glosa">Glosa</label>
                <textarea id="tr-glosa" name="glosa" className="input eg-glosa" rows={3} maxLength={500} value={f.glosa} readOnly={!editable} aria-invalid={err("glosa")}
                  aria-describedby={desc("glosa", "tr-glosa-h")} onChange={(e) => poner({ glosa: e.target.value })} />
                <span id="tr-glosa-h" className="hint">Para qué es el traspaso, por ejemplo «Depósito de lo cobrado el lunes».</span>
              </div>
            </div>
            {faltaTasa && (
              <p className="err" role="alert"><Icono nombre="circle-alert" /><span>No hay ninguna tasa de cambio registrada: sin ella no se puede traspasar con dólares.</span></p>
            )}
            {falla?.campo && <p id="tr-err" className="err" role="alert">{falla.texto}</p>}
          </form>

          <aside className="s-panel panel" aria-label="Traspaso">
            {fase === "hecho" && hecho ? (
              <div role="status">
                <div className={hecho.anulado ? "ok-band eg-anulado" : "ok-band"}>
                  <Icono nombre={hecho.anulado ? "triangle-alert" : "check"} /><h2>{hecho.anulado ? "Este traspaso está anulado" : "Traspaso registrado"}</h2>
                </div>
                <div className="panel-body">
                  {hecho.anulado && <p className="warn-txt">Se registró antes y después se anuló: el dinero volvió a la caja de origen. Si el traspaso sigue en pie, regístralo de nuevo con «Nuevo traspaso».</p>}
                  <dl className="rcpt" aria-label="Traspaso registrado">
                    <dt>{hecho.serie} {numero(hecho.numero)}</dt>
                    <dd className="a">{origen ? monto(hecho.total, origen.moneda) : formatearMonto(aCentavos(hecho.total))}</dd>
                  </dl>
                  <p>{origen?.nombre ?? "Origen"} → {destino?.nombre ?? "Destino"}{cambio && destino && recibido !== null ? ` (llegan ${monto(recibido / 100, destino.moneda)})` : ""}</p>
                  {lista.filter((r) => r.operacion_id === hecho.operacion_id && !hecho.anulado && conConstancia(r)).map((r) => <button key={r.operacion_id} type="button" className="btn btn-big" disabled={imprimiendo} onClick={() => void imprimir(r)}>Imprimir constancia de entrega</button>)}
                  <button type="button" className="btn btn-primary btn-big" autoFocus onClick={nuevo}>Nuevo traspaso</button>
                </div>
              </div>
            ) : (
              <>
                <div className="panel-body">
                  <dl className="lines" aria-label="Resumen del traspaso">
                    <dt>{origen ? `Saldo de ${origen.nombre}` : "Saldo de la caja de origen"}</dt><dd>{origen ? monto(origen.saldo, origen.moneda) : "—"}</dd>
                    {destino && <><dt>{`Saldo de ${destino.nombre}`}</dt><dd>{monto(destino.saldo, destino.moneda)}</dd></>}
                    {conDolares && <><dt>{tasa.de ? "Última tasa" : "Tasa contable de hoy"}</dt><dd>{tasa.valor === null ? "Falta" : tasa.de ? tasaDe(tasa.valor, tasa.de) : `${tasaTexto(tasa.valor)} Bs por dólar`}</dd></>}
                  </dl>
                </div>
                <div className="total"><span className="tl">Sale de la caja</span><span className="tv" aria-live="polite">{importe === null || !origen ? "—" : monto(importe / 100, origen.moneda)}</span></div>
                <div className="panel-body">
                  {importe !== null && origen && <p className={`eg-quedaria ${falta ? "bad" : ""}`}>{falta ? `Supera el saldo por ${monto((importe - saldo) / 100, origen.moneda)}.` : `Quedaría ${monto((saldo - importe) / 100, origen.moneda)} en ${origen.nombre}.`}</p>}
                  {conf && (
                    <div className="warn eg-dup" role="alert" id="tr-confirmar" tabIndex={-1}>
                      <Icono nombre="triangle-alert" />
                      <span>La tasa real de este cambio es <b className="num">{tasaTexto(conf.tc_real)}</b> Bs por dólar y {tasa.de ? "la última tasa contable es" : "la tasa contable de hoy es"} <b className="num">{tasa.de ? tasaDe(conf.tc, tasa.de) : tasaTexto(conf.tc)}</b>: se aleja un <b className="num">{(conf.desvio * 100).toFixed(1).replace(".", ",")} %</b>. ¿Los importes son correctos?</span>
                      <button type="button" className="btn" onClick={() => void enviar(true)}>Sí, registrar el traspaso</button>
                      <button type="button" className="enlace" onClick={() => { setConf(null); dispatch({ t: "edita" }); foco.current = origen?.moneda === "USD" ? "tr-recibido" : "tr-importe"; }}>Revisar los importes</button>
                    </div>
                  )}
                  <div className="err" role="alert" id="tr-falla" tabIndex={-1}>
                    {falla && !falla.campo && !conf && (
                      <>
                        <Icono nombre="circle-alert" />
                        <span>{falla.texto}</span>
                        {falla.sesion && <form action={salir}><button type="submit" className="enlace">Salir y entrar de nuevo</button></form>}
                      </>
                    )}
                  </div>
                  {fase === "pendiente" ? (
                    <div className="pend">
                      <p role="status">{consulta === "revisando" ? "Comprobando con el servidor si el traspaso quedó registrado…"
                        : consulta === "no_registrado" ? "El servidor confirma que este traspaso no se registró. Puedes reintentar o descartarlo."
                        : consulta === "entrar" ? "Entra de nuevo con la misma cuenta: el traspaso se comprobará solo."
                        : "No se pudo comprobar si el traspaso quedó registrado. Vuelve a revisar antes de reintentar; con la misma clave no se duplica."}</p>
                      {consulta !== "entrar" && (
                        <>
                          <button type="button" id="tr-reintentar" className="btn btn-primary btn-big" aria-describedby="tr-falla" disabled={consulta === "revisando"} onClick={() => void enviar(aceptado.current)}>Reintentar</button>
                          {consulta === "no_registrado" && <button type="button" className="btn" onClick={descartar}>Descartar</button>}
                          {consulta === "sin_respuesta" && <button type="button" className="btn" onClick={() => void consultar()}>Volver a revisar</button>}
                        </>
                      )}
                    </div>
                  ) : (
                    <button type="submit" id="tr-registrar" form="tr-form" className="btn btn-primary btn-big" disabled={fase === "enviando" || faltaTasa || conf !== null} aria-describedby="tr-falla">
                      {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : importe !== null && origen && v.ok ? `Registrar traspaso de ${monto(importe / 100, origen.moneda)}` : "Registrar traspaso"}
                    </button>
                  )}
                  <p className="saving-note" role="status">{fase === "enviando" ? "Guardando el traspaso, no cierres la página." : ""}</p>
                </div>
              </>
            )}
          </aside>
        </>
      )}

      <div className="eg-lista">
        <div className="sec-head"><h2 id="tr-hoy" className="sec">{modo === "cajas" ? "Entre cajas, hoy" : "Traspasos de hoy"}</h2>
          {otras > 0 && <Link href={rutaTraspasos(modo === "cajas" ? "banco" : "cajas")} className="enlace">{otras === 1 ? "Hay 1 más" : `Hay ${otras} más`} en «{modo === "cajas" ? "Caja y banco" : "Entre cajas"}»</Link>}</div>
        {errImp && <p className="err" role="alert"><Icono nombre="circle-alert" />{errImp}</p>}
        {!leido && (
          <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>Lista sin actualizar: los saldos y los traspasos de hoy pueden estar desfasados.{" "}
            <button type="button" className="enlace" onClick={() => void refrescar()}>Volver a leer</button></span></p>
        )}
        <div className="recent" tabIndex={0} role="region" aria-label="Traspasos de hoy">
          <table className="tbl tbl-fija apilada" aria-labelledby="tr-hoy">
            <thead><tr><th scope="col">Hora</th><th scope="col">N.º</th><th scope="col">De → a</th><th scope="col" className="col-rec">Referencia</th><th scope="col" className="num">Sale</th><th scope="col" className="num">Llega</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
            <tbody>
              {suyas.length === 0 ? <tr><td colSpan={7} className="vacio">{modo === "cajas" ? "Hoy no hay traspasos entre cajas." : "Hoy no hay traspasos entre caja y banco."}</td></tr>
                : suyas.map((r) => (
                  <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                    <td className="mono" data-rotulo="Hora">{hora(r.created_at)}</td>
                    <td className="num" data-rotulo="N.º">{r.serie} {numero(r.numero)}</td>
                    <td className="tr-ruta" title={r.glosa ?? undefined}>
                      <span>{r.origen_nombre}</span><span>→ {r.destino_nombre}</span>{r.anulado && <span className="tag-void">Anulado</span>}
                    </td>
                    <td className="cut col-rec" title={r.referencia ?? undefined} data-rotulo="Referencia">{r.referencia ?? ""}</td>
                    <td className="num" data-rotulo="Sale">{monto(r.total, r.moneda_origen)}</td>
                    <td className="num" data-rotulo="Llega">{monto(r.importe_destino, r.moneda_destino)}</td>
                    <td>
                      {conConstancia(r) && <button type="button" className="enlace" disabled={imprimiendo} aria-label={`Imprimir la constancia de ${r.serie} ${numero(r.numero)}`} onClick={() => void imprimir(r)}>Constancia</button>}{" "}
                      {!soloLectura && !r.anulado && <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${r.serie} ${numero(r.numero)}`} onClick={() => setAnular(r.operacion_id)}>Anular</button>}
                    </td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
      </div>
      {paraImprimir && <TraspasoImpreso org={org} t={paraImprimir} />}
      <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)} alAnular={(ids) => { ids.forEach((id) => dispatch({ t: "anulado", id })); void refrescar(); }} />
    </div>
    </>
  );
}
