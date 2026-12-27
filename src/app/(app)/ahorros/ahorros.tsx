"use client";

import { useEffect, useReducer, useRef, useState } from "react";
import Link from "next/link";
import { flushSync } from "react-dom";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { AnularRecibos } from "@/components/anular-recibos";
import { BotonReimprimir } from "@/components/boton-reimprimir";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { AjustarImpresion, RecibosImpresos, useAjuste } from "@/components/recibos-impresos";
import { salir } from "@/lib/acciones-sesion";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearMonto, parsearMonto } from "@/lib/dinero";
import type { ReciboImpreso } from "@/lib/impresion";
import { escribe, type Rol } from "@/lib/menu";
import { imprimirRecibos } from "../cobrar/acciones";
import { INICIAL, siguiente } from "@/lib/envio-estado";
import { almacenDeSesion, borrarPendiente, guardarPendiente, leerPendiente } from "@/lib/envio-pendiente";
import { ahorroCerrado, type Plazos } from "@/lib/plazos";
import { AHORRO_VACIO, tasaTexto, validarAhorro, type EntradaAhorro } from "@/lib/tesoreria-entrada";
import { imprimirComo } from "@/lib/imprimir";
import { soloElUltimo } from "@/lib/ultimo-pedido";
import { ahorroDeSocio, consultarAhorro, leerAhorros, registrarAhorro, type Ahorrado, type Ahorro, type Movimiento } from "./acciones";
import type { Fila, Tasa } from "./datos";
import { llaveDe } from "@/lib/contingencia";
import { useFijarPapel, usePapel } from "../caja/contingencia/papel";
import { EntraA, useCajas } from "../caja/entra-a";
import { cajaElegida, type CajaCobro } from "@/lib/cajas-cobro";

// Las fases y sus transiciones viven en src/lib/envio-estado.ts (puro y probado). pendiente: la respuesta se perdió y no sabemos si el servidor
// registró el ahorro; la clave se conserva (también en sessionStorage, para sobrevivir a una recarga) hasta preguntar al servidor por ella.
const LLAVE = "ahorro-pendiente";
const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });
const numero = (n: number) => String(n).padStart(6, "0");
const monto = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;

type Datos = { lista: Fila[]; tasa: Tasa; plazos: Plazos; cajas: CajaCobro[] | null };
type Persona = { nombre: string; codigo: string; placa: string | null };

export function Ahorros({ usuario, rol, mira, inicial }: { usuario: string; rol: Rol; mira: boolean; inicial: Datos | null }) {
  const papel = usePapel(); // recibo del talonario de contingencia
  const llave = llaveDe(LLAVE, papel);
  // mira: fiscalización, y el delegado mientras no le habiliten el ahorro. Buscan y leen, sin registrar ni imprimir.
  // Todo lo que viene del servidor vive en el estado y se relee con una acción, no con router.refresh(): si esa lectura falla, la pantalla (y la clave de un envío pendiente) no se pierde.
  const [datos, setDatos] = useState<Datos>(inicial ?? { lista: [], tasa: { fecha: "", valor: null, ultima: null }, plazos: { ahorro: null, canaston: null }, cajas: null });
  const { lista, tasa, plazos } = datos;
  const cierre = plazos.ahorro?.cerrado ? plazos.ahorro : null; // fuera de plazo solo registra Contabilidad, con un motivo
  const [leido, setLeido] = useState(inicial !== null); // false = la última lectura falló: lo que se ve puede estar desfasado
  const [f, setF] = useState<EntradaAhorro>(AHORRO_VACIO);
  const [persona, setPersona] = useState<Persona | null>(null);
  const [delSocio, setDelSocio] = useState<{ ahorrado: Ahorrado; movimientos: Movimiento[] } | "error" | null>(null); // del socio elegido
  const [ultimoAhorrado] = useState(soloElUltimo); // la respuesta de un socio anterior no se muestra bajo el nuevo
  const [est, dispatch] = useReducer(siguiente, INICIAL);
  const fase = est.fase;
  useFijarPapel(fase === "enviando" || fase === "pendiente");
  const falla = est.fase === "edicion" || est.fase === "pendiente" ? est.falla : null;
  const consulta = est.fase === "pendiente" ? est.consulta : null;
  const hecho = est.fase === "hecho" ? est.hecho : null;
  const [paraImprimir, setParaImprimir] = useState<ReciboImpreso[] | null>(null);
  const [anular, setAnular] = useState<string | null>(null); // operación del ahorro que se anula
  const [imprimiendo, setImprimiendo] = useState(false);
  const [errImp, setErrImp] = useState("");
  const [ajuste] = useAjuste();
  const clave = useRef<string | null>(null); // una por ahorro pretendido: se conserva en los reintentos y se renueva si cambia algo
  const enVuelo = useRef(false);
  const buscador = useRef<ControlBusqueda>(null);
  const foco = useRef<string | null>(null); // id a enfocar después del próximo render (antes el campo puede seguir deshabilitado o no existir)
  const editable = mira || est.fase === "edicion"; // quien solo mira siempre puede buscar

  const cajas = useCajas(datos.cajas);
  // Lo que se envía: al editar, con la caja que se ve; después, lo guardado en el primer envío.
  const fe = est.fase === "edicion" ? { ...f, caja: cajaElegida(cajas, "ahorro", f.moneda, f.caja) } : f;
  const v = validarAhorro(f);
  const importe = v.ok ? v.importe : parsearMonto(f.importe);
  const enDolares = f.moneda === "USD";
  // Sin tasa de hoy no se ahorra en dólares. Si la lectura falló no se bloquea: la base lo rechaza con su propio mensaje.
  const sinPlazo = cierre !== null && !escribe(rol);
  const faltaTasa = enDolares && leido && tasa.valor === null;

  function poner(cambio: Partial<EntradaAhorro>) {
    clave.current = null; // otros datos = otro ahorro
    dispatch({ t: "edita" });
    setF((a) => ({ ...a, ...cambio }));
  }

  function pedirFoco(campo?: string) {
    foco.current = campo === "persona" ? "buscador" : campo ? `ah-${campo}` : "ah-falla";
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

  // Devuelve lo leído, o null si no se pudo. No toca el formulario ni la clave ni muestra errores: solo marca la lectura como desfasada.
  async function refrescar(): Promise<Datos | null> {
    try {
      const r = await leerAhorros(papel?.fecha, papel?.usuario);
      if (!r.ok) {
        setLeido(false);
        return null;
      }
      setDatos({ lista: r.lista, tasa: r.tasa, plazos: r.plazos, cajas: r.cajas });
      setLeido(true);
      return r;
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      setLeido(false);
      return null;
    }
  }

  // Con id null solo limpia (y deja sin efecto lo que aún esté en camino).
  async function leerAhorrado(id: string | null) {
    setDelSocio(null);
    try {
      const r = await ultimoAhorrado(async () => (id ? ahorroDeSocio(id) : null));
      if (r?.v) setDelSocio(r.v.ok ? r.v : "error");
    } catch (e) {
      unstable_rethrow(e);
      setDelSocio("error");
    }
  }

  async function enviar() {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    const val = validarAhorro(fe);
    if (!val.ok) {
      // Pendiente: los campos están bloqueados, el error se dice junto al botón.
      const campo = fase === "pendiente" ? undefined : val.campo;
      dispatch({ t: "falla", falla: { texto: val.error, campo } });
      pedirFoco(campo);
      return;
    }
    if (faltaTasa) return;
    // En un reintento decide el servidor: si ya se había registrado, lo devuelve aunque el plazo haya cerrado.
    if (cierre && fase === "edicion") {
      if (sinPlazo) return;
      if (!f.motivo.trim()) {
        dispatch({ t: "falla", falla: { texto: "Escribe el motivo de recibirlo fuera de plazo.", campo: "motivo" } });
        pedirFoco("motivo");
        return;
      }
    }
    const desdePendiente = fase === "pendiente";
    enVuelo.current = true;
    setF(fe); // lo que se envía queda fijo mientras no haya respuesta
    dispatch({ t: "envia" });
    clave.current ??= crypto.randomUUID();
    // Antes de enviar: si la respuesta se pierde y la pestaña se recarga, la clave sigue disponible para preguntar por ella.
    guardarPendiente(almacenDeSesion(), llave, { usuario, clave: clave.current, entrada: fe, aceptado: false, persona: persona ? { nombre: persona.nombre, codigo: persona.codigo } : null });
    let r;
    try {
      r = await registrarAhorro(clave.current, fe, papel);
    } catch (e) {
      enVuelo.current = false;
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar, no es un corte de red
      return sinRespuesta("No hay respuesta del servidor.");
    }
    enVuelo.current = false;
    if (r.ok) return registrado(r.ahorro);
    if (r.motivo === "servicio") return sinRespuesta("El servicio no respondió.");
    if (desdePendiente && (r.motivo === "sesion" || r.motivo === "permiso")) {
      // El envío anterior pudo haberse registrado: no se descarta nada; se vuelve a entrar y la pantalla lo comprueba con la misma clave.
      dispatch({ t: "sin_respuesta", falla: { texto: r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso. El ahorro puede haberse registrado: al volver a entrar, esta pantalla lo comprueba." : "Tu cuenta ya no tiene permiso para registrar ahorros. Puede haberse registrado: entra con otra cuenta o pide permiso, y esta pantalla lo comprueba.", sesion: true } });
      dispatch({ t: "consulta", consulta: "entrar" });
      return;
    }
    borrarPendiente(almacenDeSesion(), llave); // el servidor respondió: este envío no se registró
    if (r.motivo === "sesion") dispatch({ t: "rechazado", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso.", sesion: true } });
    else {
      const campo = r.motivo === "entrada" ? r.campo : r.motivo === "sin_tasa" ? "moneda" : undefined;
      dispatch({ t: "rechazado", falla: { texto: r.mensaje ?? "No se pudo registrar el ahorro.", campo } });
      pedirFoco(campo);
    }
    if (r.motivo === "negocio" || r.motivo === "sin_tasa") void refrescar(); // la tasa o los datos pudieron cambiar en otro puesto
  }

  function registrado(a: Ahorro) {
    borrarPendiente(almacenDeSesion(), llave);
    dispatch({ t: "registrado", hecho: a });
    void refrescar(); // lista de hoy
    void leerAhorrado(f.persona || null); // lo ahorrado ya incluye este
  }

  function sinRespuesta(texto: string) {
    dispatch({ t: "sin_respuesta", falla: { texto: `${texto} El ahorro puede haberse registrado.` } });
    foco.current = "ah-reintentar";
    void consultar();
  }

  // Pregunta al servidor por la clave (espera si el envío sigue en curso). Solo «no registrado» permite descartar: sin respuesta no se sabe nada.
  async function consultar() {
    if (!clave.current) return;
    dispatch({ t: "consultando" });
    try {
      const r = await consultarAhorro(clave.current);
      if (!r.ok) {
        if (r.motivo === "sesion") dispatch({ t: "consulta", consulta: "entrar", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso. El ahorro puede haberse registrado: al volver a entrar, esta pantalla lo comprueba.", sesion: true } });
        else dispatch({ t: "consulta", consulta: "sin_respuesta" });
      } else if (r.ahorro) registrado(r.ahorro);
      else dispatch({ t: "consulta", consulta: "no_registrado" });
    } catch (e) {
      unstable_rethrow(e);
      dispatch({ t: "consulta", consulta: "sin_respuesta" });
    }
  }

  function descartar() {
    borrarPendiente(almacenDeSesion(), llave);
    clave.current = null;
    dispatch({ t: "descarta" });
    foco.current = "ah-importe";
  }

  function nuevo() {
    borrarPendiente(almacenDeSesion(), llave);
    clave.current = null;
    dispatch({ t: "nuevo" });
    setErrImp("");
    setF(AHORRO_VACIO);
    setPersona(null);
    void leerAhorrado(null);
    buscador.current?.limpiar();
    foco.current = "buscador";
  }

  // Al montar (y cuando Next vuelve a mostrar esta pantalla oculta): datos frescos; con un envío sin respuesta, a preguntar por su clave; y si la pantalla
  // es nueva y quedó un envío guardado de este usuario, se restaura.
  /* eslint-disable react-hooks/set-state-in-effect -- sessionStorage solo existe en el navegador: no se puede leer al renderizar sin romper la hidratación */
  useEffect(() => {
    void refrescar();
    if (mira) return; // no tiene formulario: un envío guardado de cuando registraba no se restaura ni se consulta (dejaría el buscador bloqueado)
    if (est.fase === "pendiente") {
      void consultar();
      return;
    }
    if (clave.current) return; // un envío en curso o un ahorro ya hecho en esta pantalla
    const p = leerPendiente(almacenDeSesion(), llave, usuario, AHORRO_VACIO, ["motivo", "caja"]);
    if (!p) return;
    clave.current = p.clave;
    setF(p.entrada);
    setPersona(p.persona ? { ...p.persona, placa: null } : null);
    dispatch({ t: "restaura", falla: { texto: "Esta pantalla se cerró o se recargó mientras se guardaba un ahorro. Se comprueba si quedó registrado." } });
    foco.current = "ah-reintentar";
    void consultar();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  /* eslint-enable react-hooks/set-state-in-effect */

  // Igual que /egresos: se registra en el servidor antes de abrir el diálogo; si se cancela, la siguiente impresión sale como COPIA.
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
        await imprimirComo("documento");
      } catch {
        setParaImprimir(null);
        setErrImp("No se pudo abrir la impresión. Revisa la impresora y vuelve a intentarlo.");
      }
    } catch (e) {
      unstable_rethrow(e);
      setErrImp("No hay conexión con el servidor. Revisa la red y vuelve a intentarlo.");
    } finally {
      setImprimiendo(false);
    }
  }

  const err = (campo: string) => falla?.campo === campo || undefined;
  const desc = (campo: string, ayuda?: string) => [ayuda, err(campo) && "ah-err"].filter(Boolean).join(" ") || undefined;
  const hechoMoneda = f.moneda;
  const saldo = delSocio === null ? "—" : delSocio === "error" ? "No se pudo leer" : delSocio.ahorrado.length === 0 ? "Nada todavía" : delSocio.ahorrado.map((a) => monto(a.saldo, a.moneda)).join(" · ");
  const reimprimir = (r: { operacion_id: string; serie: string; numero: number }) => (
    <BotonReimprimir recibo={`${r.serie} ${numero(r.numero)}`} disabled={imprimiendo} onClick={() => void imprimir(r.operacion_id)} />
  );

  return (
    <div className={mira ? "eg eg-consulta" : "eg"}>
      <form id="ah-form" className="eg-form frm" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(); }}>
        {!mira && <p className="hint">Ahorro que el socio deja en la caja sin pagar una hoja. Queda guardado a su nombre, no es un ingreso del sindicato y no genera interés.</p>}
        <fieldset className="eg-ben" disabled={!editable}>
          <legend>Socio</legend>
          <CajaBusqueda ref={buscador} etiqueta="Buscar socio" placeholder="Placa, nombre, documento o código" ocupado={!editable} errorId={falla?.campo === "persona" ? "ah-err" : undefined}
            alElegir={(x) => {
              poner({ persona: x.persona_id, vehiculo: x.vehiculo_id ?? "" });
              setPersona({ nombre: x.nombre, codigo: x.persona_codigo, placa: x.placa_actual });
              void leerAhorrado(x.persona_id);
            }}
            alEditar={() => { poner({ persona: "", vehiculo: "" }); setPersona(null); void leerAhorrado(null); }} />
          <p className="hint" role="status">{persona ? `Ahorro de ${persona.nombre} · Cód. ${persona.codigo}${persona.placa ? ` · ${formatearPlaca(persona.placa)}` : ""}.` : "Elige al socio de la lista."}</p>
        </fieldset>
        {!mira && <div className="frm-campos">
          <div className="field">
            <label htmlFor="ah-moneda">Moneda</label>
            <select id="ah-moneda" name="moneda" className="input" value={f.moneda} disabled={!editable} aria-invalid={err("moneda")} aria-describedby={desc("moneda")} onChange={(e) => poner({ moneda: e.target.value })}>
              <option value="BOB">Bolivianos (Bs)</option>
              <option value="USD">Dólares (USD)</option>
            </select>
          </div>
          <div className="field">
            <label htmlFor="ah-importe">Importe ({enDolares ? "USD" : "Bs"})</label>
            <input id="ah-importe" name="importe" className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={err("importe")}
              aria-describedby={desc("importe", "ah-importe-h")} onChange={(e) => poner({ importe: e.target.value })} />
            <span id="ah-importe-h" className="hint">Lo que el socio deja ahora. Mínimo 0,10.</span>
          </div>
          {cierre && !sinPlazo && (
            <div className="field">
              <label htmlFor="ah-motivo">Motivo de recibirlo fuera de plazo</label>
              <input id="ah-motivo" name="motivo" className="input" autoComplete="off" maxLength={200} value={f.motivo} readOnly={!editable} aria-required="true" aria-invalid={err("motivo")}
                aria-describedby={desc("motivo", "ah-motivo-h")} onChange={(e) => poner({ motivo: e.target.value })} />
              <span id="ah-motivo-h" className="hint">Queda en los movimientos del socio con tu usuario. No sale en el recibo ni en el asiento.</span>
            </div>
          )}
        </div>}
        {cierre && !mira && <p className="eg-aviso" role="status"><Icono nombre="triangle-alert" /><span>{ahorroCerrado(cierre)}{sinPlazo && " Hasta entonces solo la registra Contabilidad."}</span></p>}
        {faltaTasa && (
          <p className="err" role="alert"><Icono nombre="circle-alert" /><span>Falta la tasa de cambio {papel ? "de ese día" : "de hoy"}: sin ella no se puede ahorrar en dólares.{" "}
            {escribe(rol) ? <Link href="/configuracion/cambio" className="enlace">{papel ? "Registrar la tasa" : "Registrar la tasa de hoy"}</Link> : "La registra Contabilidad"}{tasa.ultima ? ` (la última fue ${tasaTexto(tasa.ultima.valor)} del ${tasa.ultima.fecha.split("-").reverse().join("/")})` : ""}.</span></p>
        )}
        {falla?.campo && <p id="ah-err" className="err" role="alert">{falla.texto}</p>}
      </form>

      {!mira && <aside className="s-panel panel" aria-label="Ahorro">
        {fase === "hecho" && hecho ? (
          <div role="status">
            <div className={hecho.anulado ? "ok-band eg-anulado" : "ok-band"}>
              <Icono nombre={hecho.anulado ? "triangle-alert" : "check"} /><h2>{hecho.anulado ? "Este ahorro está anulado" : "Ahorro registrado"}</h2>
            </div>
            <div className="panel-body">
              {hecho.anulado && <p className="warn-txt">Se registró antes y después se anuló: el dinero ya no está en la caja de ahorro. Si el socio sí ahorró, regístralo de nuevo con «Nuevo ahorro».</p>}
              <dl className="rcpt" aria-label="Recibo emitido">
                <dt>{hecho.serie} {numero(hecho.numero)}</dt>
                <dd className="d">{persona?.nombre ?? "Socio"}</dd>
                <dd className="a">{monto(hecho.total, hechoMoneda)}</dd>
              </dl>
              <button type="button" className="btn" disabled={imprimiendo} onClick={() => void imprimir(hecho.operacion_id)}>{imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button>
              <p className="err" role="alert">{errImp}</p>
              <button type="button" className="btn btn-primary btn-big" autoFocus onClick={nuevo}>Nuevo ahorro</button>
            </div>
          </div>
        ) : (
          <>
            <div className="panel-body">
              <dl className="lines" aria-label="Lo ya ahorrado por el socio">
                <dt>Ya ahorrado por el socio</dt>
                <dd>{saldo}</dd>
                {enDolares && <><dt>{papel ? "Tasa de ese día" : "Tasa de hoy"}</dt><dd>{tasa.valor === null ? "Falta" : `${tasaTexto(tasa.valor)} Bs por dólar`}</dd></>}
              </dl>
            </div>
            <div className="total"><span className="tl">Entra a la caja de ahorro</span><span className="tv" aria-live="polite">{importe === null ? "—" : monto(importe / 100, f.moneda)}</span></div>
            <div className="panel-body">
              <EntraA cajas={cajas} tipo="ahorro" moneda={f.moneda} valor={fe.caja} fijo={est.fase !== "edicion"} onChange={(c) => poner({ caja: c })} />
              <div className="err" role="alert" id="ah-falla" tabIndex={-1}>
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
                  <p role="status">{consulta === "revisando" ? "Comprobando con el servidor si el ahorro quedó registrado…"
                    : consulta === "no_registrado" ? "El servidor confirma que este ahorro no se registró. Puedes reintentar o descartarlo."
                    : consulta === "entrar" ? "Entra de nuevo con la misma cuenta: el ahorro se comprobará solo."
                    : "No se pudo comprobar si el ahorro quedó registrado. Vuelve a revisar antes de reintentar; con la misma clave no se duplica."}</p>
                  {consulta !== "entrar" && (
                    <>
                      <button type="button" id="ah-reintentar" className="btn btn-primary btn-big" aria-describedby="ah-falla" disabled={consulta === "revisando"} onClick={() => void enviar()}>Reintentar</button>
                      {consulta === "no_registrado" && <button type="button" className="btn" onClick={descartar}>Descartar</button>}
                      {consulta === "sin_respuesta" && <button type="button" className="btn" onClick={() => void consultar()}>Volver a revisar</button>}
                    </>
                  )}
                </div>
              ) : (
                <button type="submit" id="ah-registrar" form="ah-form" className="btn btn-primary btn-big" disabled={fase === "enviando" || faltaTasa || sinPlazo} aria-describedby="ah-falla">
                  {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : importe !== null && v.ok ? `Registrar ahorro de ${monto(importe / 100, f.moneda)}` : "Registrar ahorro"}
                </button>
              )}
              <p className="saving-note" role="status">{fase === "enviando" ? "Guardando el ahorro, no cierres la página." : ""}</p>
            </div>
          </>
        )}
      </aside>}

      <div className="eg-lista">
        {persona && (
          <>
            <div className="sec-head"><h2 id="ah-mov" className="sec">Movimientos de {persona.nombre}</h2></div>
            <p role="status">Ahorrado: <b className="num">{saldo}</b></p>
            {delSocio !== null && delSocio !== "error" && (
              <div className="recent" tabIndex={0} role="region" aria-labelledby="ah-mov">
                <table className="tbl" aria-labelledby="ah-mov">
                  <thead><tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
                  <tbody>
                    {delSocio.movimientos.length === 0 ? <tr><td colSpan={4} className="vacio">Todavía no tiene ahorros.</td></tr>
                      : delSocio.movimientos.map((m) => (
                        <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                          <td className="num">{formatearFecha(m.fecha)}</td>
                          <td className="num">{m.serie} {numero(m.numero)}{m.anulado && <span className="tag-void">Anulado</span>}{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.fuera_plazo !== null && <span className="hint"> Fuera de plazo{m.fuera_plazo && `: ${m.fuera_plazo}`}</span>}</td>
                          <td className="num">{monto(m.importe, m.moneda)}</td>
                          {/* Solo el recibo AH: el ahorro pagado junto con hojas sale en el recibo de la hoja. La devolución y lo recibido fuera de plazo no los imprime AUX. */}
                          <td>{m.serie === "AH" && !mira && !((rol === "AUX" || rol === "VEN") && Number(m.importe) < 0) && !(rol === "AUX" && m.fuera_plazo !== null) && reimprimir(m)}</td>
                        </tr>
                      ))}
                  </tbody>
                </table>
              </div>
            )}
          </>
        )}
        <div className="sec-head"><h2 id="ah-hoy" className="sec">Ahorros de hoy</h2>{!mira && <AjustarImpresion />}</div>
        {!leido && (
          <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>Lista sin actualizar: los ahorros de hoy pueden estar desfasados.{" "}
            <button type="button" className="enlace" onClick={() => void refrescar()}>Volver a leer</button></span></p>
        )}
        {errImp && fase !== "hecho" && <p className="err" role="alert">{errImp}</p>}
        <div className="recent" tabIndex={0} role="region" aria-label="Ahorros de hoy">
          <table className="tbl" aria-labelledby="ah-hoy">
            <thead><tr><th scope="col">Hora</th><th scope="col">N.º</th><th scope="col">Socio</th><th scope="col" className="col-rec">Placa</th><th scope="col" className="num">Importe</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
            <tbody>
              {lista.length === 0 ? <tr><td colSpan={6} className="vacio">Todavía no se registró ningún ahorro hoy.</td></tr>
                : lista.map((r) => (
                  <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                    <td className="num">{hora(r.created_at)}</td>
                    <td className="num">{r.serie} {numero(r.numero)}</td>
                    <td className="cut" title={r.persona ?? undefined}>
                      <div className="eg-celda"><span className="eg-nom">{r.persona ?? "—"}</span>{r.anulado && <span className="tag-void">Anulado</span>}</div>
                    </td>
                    <td className="cut col-rec num">{r.placa ? formatearPlaca(r.placa) : ""}</td>
                    <td className="num">{monto(r.total, r.moneda)}</td>
                    <td>{!mira && reimprimir(r)}
                      {escribe(rol) && !r.anulado && <> <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${r.serie} ${numero(r.numero)}`} onClick={() => setAnular(r.operacion_id)}>Anular</button></>}</td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
      </div>
      <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)}
        alAnular={(ids) => { ids.forEach((id) => dispatch({ t: "anulado", id })); void refrescar(); void leerAhorrado(f.persona || null); }} />
      {paraImprimir && <RecibosImpresos recibos={paraImprimir} ajuste={ajuste} />}
    </div>
  );
}
