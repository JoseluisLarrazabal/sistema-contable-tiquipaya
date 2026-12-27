"use client";

import { Fragment, useEffect, useReducer, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { Combobox } from "@/components/combobox";
import { AnularRecibos } from "@/components/anular-recibos";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { RecibosImpresos, useAjuste } from "@/components/recibos-impresos";
import { salir } from "@/lib/acciones-sesion";
import { aCentavos, formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { validarEgreso, VACIA, type EntradaEgreso } from "@/lib/egresos-entrada";
import type { ReciboImpreso } from "@/lib/impresion";
import { imprimirRecibos } from "../cobrar/acciones";
import { INICIAL, siguiente } from "@/lib/envio-estado";
import { almacenDeSesion, borrarPendiente, guardarPendiente, leerPendiente } from "@/lib/envio-pendiente";
import { consultarEgreso, crearConceptoRapido, leerEgresos, leerEgresosPeriodo, registrarEgreso, type Egreso } from "./acciones";
import { imprimirComo } from "@/lib/imprimir";

export type Caja = { codigo: string; nombre: string; saldo: number; banco: boolean };
export type Concepto = { codigo: string; nombre: string; fondo: string | null };
export type Fondo = { codigo: string; nombre: string };
export type Fila = { operacion_id: string; serie: string; numero: number; beneficiario: string | null; concepto: string; total: number | string; anulado: boolean; created_at: string; moneda: "BOB" | "USD"; cantidad?: number };

// Las fases y sus transiciones viven en src/lib/envio-estado.ts (puro y probado). pendiente: la respuesta se perdió y no sabemos si el servidor
// registró el egreso; la clave se conserva (también en sessionStorage, para sobrevivir a una recarga) hasta preguntar al servidor por ella.

const LLAVE = "egreso-pendiente"; // la llave guardada de egresos no cambia
const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });
const numero = (n: number) => String(n).padStart(6, "0");

type Datos = { cajas: Caja[]; conceptos: Concepto[]; fondos: Fondo[]; lista: Fila[] };

export function Egresos({ usuario, soloLectura, inicial }: { usuario: string; soloLectura: boolean; inicial: Datos | null }) {
  // Todo lo que viene del servidor vive en el estado y se relee con una acción, no con router.refresh(): si esa lectura falla, la pantalla (y la clave de un envío pendiente) no se pierde.
  const [datos, setDatos] = useState<Datos>(inicial ?? { cajas: [], conceptos: [], fondos: [], lista: [] });
  const { cajas, conceptos, fondos, lista } = datos;
  const [leido, setLeido] = useState(inicial !== null); // false = la última lectura falló: lo que se ve puede estar desfasado
  const [f, setF] = useState<EntradaEgreso>({ ...VACIA, caja: cajas[0]?.codigo ?? "" });
  const [modo, setModo] = useState<"libre" | "persona">("libre");
  const [persona, setPersona] = useState<{ nombre: string; codigo: string } | null>(null);
  const [est, dispatch] = useReducer(siguiente, INICIAL);
  const fase = est.fase;
  const falla = est.fase === "edicion" || est.fase === "pendiente" ? est.falla : null;
  const dup = est.fase === "edicion" ? est.dup : null;
  const consulta = est.fase === "pendiente" ? est.consulta : null;
  const hecho = est.fase === "hecho" ? est.hecho : null;
  const [paraImprimir, setParaImprimir] = useState<ReciboImpreso[] | null>(null);
  const [anular, setAnular] = useState<string | null>(null); // operación del egreso que se anula
  const [imprimiendo, setImprimiendo] = useState(false);
  const [desde, setDesde] = useState("");
  const [hasta, setHasta] = useState("");
  const [conceptoFiltro, setConceptoFiltro] = useState("");
  const [listaPeriodo, setListaPeriodo] = useState<Fila[] | null>(null);
  const [cargandoPeriodo, setCargandoPeriodo] = useState(false);
  const [errImp, setErrImp] = useState("");
  const [ajuste] = useAjuste();
  const clave = useRef<string | null>(null); // una por egreso pretendido: se conserva en los reintentos y se renueva si cambia algo
  const enVuelo = useRef(false);
  const aceptado = useRef(false);
  const buscador = useRef<ControlBusqueda>(null);
  const foco = useRef<string | null>(null); // id a enfocar después del próximo render (antes el campo puede seguir deshabilitado o no existir)

  // La caja elegida, o la primera si aún no hay una (la primera lectura pudo fallar) o ya no existe: lo que muestra el selector es lo que se envía.
  const cajaSel = cajas.some((c) => c.codigo === f.caja) ? f.caja : (cajas[0]?.codigo ?? "");
  const fe = { ...f, caja: cajaSel };
  const caja = cajas.find((c) => c.codigo === cajaSel);
  const saldo = caja ? aCentavos(caja.saldo) : 0;
  const v = validarEgreso(fe);
  const importe = v.ok ? v.importe : parsearMonto(f.importe);
  const falta = importe !== null && importe > saldo;
  // El fondo no se elige: es el del concepto (contadora, 24-dic). Viaja el que se ve, para que la base rechace si cambió mientras tanto.
  const fondoDe = (codigo: string) => conceptos.find((c) => c.codigo === codigo)?.fondo ?? null;
  const fondo = fondoDe(f.concepto);
  const fondoCerrado = leido && fondo !== null && !fondos.some((x) => x.codigo === fondo);
  const editable = est.fase === "edicion" && !est.recargando;

  function poner(cambio: Partial<EntradaEgreso>) {
    clave.current = null; // otros datos = otro egreso
    dispatch({ t: "edita" });
    setF((a) => ({ ...a, ...cambio }));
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

  // Devuelve lo leído, o null si no se pudo. No toca el formulario ni la clave ni muestra errores: solo marca la lectura como desfasada.
  async function refrescar(): Promise<Datos | null> {
    try {
      const r = await leerEgresos();
      if (!r.ok) {
        setLeido(false);
        return null;
      }
      setDatos(r);
      setLeido(true);
      return r;
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      setLeido(false);
      return null;
    }
  }

  async function consultarPeriodo() {
    if (!desde || !hasta) return;
    setCargandoPeriodo(true);
    try {
      const r = await leerEgresosPeriodo(desde, hasta);
      if (r.ok) { setListaPeriodo(r.lista); setConceptoFiltro(""); }
      else setListaPeriodo(null);
    } finally {
      setCargandoPeriodo(false);
    }
  }

  async function enviar(aceptar: boolean) {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    const val = validarEgreso(fe);
    if (!val.ok) {
      dispatch({ t: "falla", falla: { texto: val.error, campo: val.campo } });
      pedirFoco(val.campo);
      return;
    }
    const desdePendiente = fase === "pendiente";
    enVuelo.current = true;
    aceptado.current = aceptar;
    dispatch({ t: "envia" });
    clave.current ??= crypto.randomUUID();
    // Antes de enviar: si la respuesta se pierde y la pestaña se recarga, la clave sigue disponible para preguntar por ella.
    guardarPendiente(almacenDeSesion(), LLAVE, { usuario, clave: clave.current, entrada: fe, aceptado: aceptar, persona });
    let r;
    try {
      r = await registrarEgreso(clave.current, fe, aceptar);
    } catch (e) {
      enVuelo.current = false;
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar, no es un corte de red
      return sinRespuesta("No hay respuesta del servidor.");
    }
    if (r.ok) {
      enVuelo.current = false;
      return registrado(r.egreso);
    }
    if (r.motivo === "servicio") {
      enVuelo.current = false;
      return sinRespuesta("El servicio no respondió.");
    }
    if (desdePendiente && (r.motivo === "sesion" || r.motivo === "permiso")) {
      // El envío anterior pudo haberse registrado: no se descarta nada; se vuelve a entrar y la pantalla lo comprueba con la misma clave.
      enVuelo.current = false;
      dispatch({ t: "sin_respuesta", falla: { texto: r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso. El egreso puede haberse registrado: al volver a entrar, esta pantalla lo comprueba." : "Tu cuenta ya no tiene permiso para este egreso. Puede haberse registrado: entra con otra cuenta o pide permiso, y esta pantalla lo comprueba.", sesion: true } });
      dispatch({ t: "consulta", consulta: "entrar" });
      return;
    }
    borrarPendiente(almacenDeSesion(), LLAVE); // el servidor respondió: este envío no se registró
    if (r.motivo === "duplicado") {
      enVuelo.current = false;
      dispatch({ t: "duplicado", previo: r.previo });
      foco.current = "eg-dup";
      return;
    }
    const campo = r.motivo === "entrada" ? r.campo : undefined;
    if (r.motivo === "recargar") {
      // El formulario queda bloqueado hasta terminar de releer: así lo que llega no pisa lo que la persona esté cambiando.
      dispatch({ t: "rechazado", recargando: true, falla: { texto: "El concepto cambió en Configuración. Revísalo y vuelve a registrar.", campo: "concepto" } });
      const n = await refrescar();
      clave.current = null;
      if (n) setF((a) => ({ ...a, fondo: n.conceptos.find((c) => c.codigo === a.concepto)?.fondo ?? "" })); // sin datos nuevos sigue el fondo que se ve
      enVuelo.current = false;
      pedirFoco("concepto");
      dispatch({ t: "recargada" });
      return;
    }
    enVuelo.current = false;
    if (r.motivo === "sesion") dispatch({ t: "rechazado", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso.", sesion: true } });
    else {
      dispatch({ t: "rechazado", falla: { texto: r.mensaje ?? "No se pudo registrar el egreso.", campo } });
      pedirFoco(campo);
    }
    if (r.motivo === "negocio") void refrescar(); // el saldo pudo cambiar en otro puesto
  }

  function registrado(egreso: Egreso) {
    borrarPendiente(almacenDeSesion(), LLAVE);
    dispatch({ t: "registrado", hecho: egreso });
    void refrescar(); // saldo de la caja y lista de hoy
  }

  function sinRespuesta(texto: string) {
    dispatch({ t: "sin_respuesta", falla: { texto: `${texto} El egreso puede haberse registrado.` } });
    foco.current = "eg-reintentar";
    void consultar();
  }

  // Pregunta al servidor por la clave (espera si el envío sigue en curso). Solo «no registrado» permite descartar: sin respuesta no se sabe nada.
  async function consultar() {
    if (!clave.current) return;
    dispatch({ t: "consultando" });
    try {
      const r = await consultarEgreso(clave.current);
      if (!r.ok) {
        if (r.motivo === "sesion") dispatch({ t: "consulta", consulta: "entrar", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso. El egreso puede haberse registrado: al volver a entrar, esta pantalla lo comprueba.", sesion: true } });
        else dispatch({ t: "consulta", consulta: "sin_respuesta" });
      } else if (r.egreso) registrado(r.egreso);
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
    foco.current = "eg-importe";
  }

  function nuevo() {
    borrarPendiente(almacenDeSesion(), LLAVE);
    clave.current = null;
    dispatch({ t: "nuevo" });
    setErrImp("");
    setF({ ...VACIA, caja: caja?.banco ? (cajas[0]?.codigo ?? "") : cajaSel }); // el siguiente pago en efectivo no sale del banco por descuido
    setModo("libre");
    setPersona(null);
    buscador.current?.limpiar();
    foco.current = "eg-concepto"; // el selector sigue deshabilitado hasta el próximo render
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
    if (clave.current) return; // un envío en curso o un egreso ya hecho en esta pantalla
    const p = leerPendiente(almacenDeSesion(), LLAVE, usuario, VACIA);
    if (!p) return;
    clave.current = p.clave;
    aceptado.current = p.aceptado;
    setF(p.entrada);
    setModo(p.entrada.persona ? "persona" : "libre");
    setPersona(p.persona);
    dispatch({ t: "restaura", falla: { texto: "Esta pantalla se cerró o se recargó mientras se guardaba un egreso. Se comprueba si quedó registrado." } });
    foco.current = "eg-reintentar";
    void consultar();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  /* eslint-enable react-hooks/set-state-in-effect */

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
        imprimirComo("documento");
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
  const sinCajas = cajas.length === 0;
  const listaPeriodoFiltrada = listaPeriodo ? (conceptoFiltro ? listaPeriodo.filter((r) => r.concepto === conceptoFiltro) : listaPeriodo) : null;
  const gruposPeriodo = listaPeriodoFiltrada
    ? Object.values(listaPeriodoFiltrada.reduce<Record<string, { concepto: string; items: Fila[]; total: number; cantidad: number }>>((acc, r) => {
        const g = acc[r.concepto] ?? (acc[r.concepto] = { concepto: r.concepto, items: [], total: 0, cantidad: 0 });
        g.items.push(r);
        g.total += aCentavos(Number(r.total));
        g.cantidad += r.cantidad ?? 1;
        return acc;
      }, {})).sort((a, b) => a.concepto.localeCompare(b.concepto))
    : null;
  const totalPeriodoCentavos = (listaPeriodoFiltrada ?? []).reduce((s, r) => s + aCentavos(Number(r.total)), 0);

  return (
    <div className={soloLectura ? "eg eg-lectura" : "eg"}>
      {!soloLectura && (
        <>
          <form id="eg-form" className="eg-form frm" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(false); }}>
            {sinCajas && leido && <p className="err" role="alert"><Icono nombre="circle-alert" />No hay una caja de ingresos en bolivianos configurada.</p>}
            <div className="frm-campos eg-fila4">
              <div className="field">
                <label htmlFor="eg-caja">Sale de</label>
                <select id="eg-caja" name="caja" className="input" value={cajaSel} disabled={!editable} aria-invalid={err("caja")} aria-describedby={desc("caja")} onChange={(e) => poner({ caja: e.target.value })}>
                  {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre} · {formatearBs(aCentavos(Number(c.saldo)))} Bs</option>)}
                </select>
              </div>
              <Combobox
                id="eg-concepto"
                etiqueta="Concepto"
                opciones={conceptos.map((c) => ({ value: c.codigo, label: c.nombre }))}
                value={f.concepto}
                onChange={(v) => {
                  if (conceptos.some((c) => c.codigo === v)) { poner({ concepto: v, fondo: fondoDe(v) ?? "" }); return; }
                  void (async () => {
                    const r = await crearConceptoRapido(v, "egreso", "EG");
                    if (r.ok) { await refrescar(); poner({ concepto: r.codigo, fondo: fondoDe(r.codigo) ?? "" }); }
                    else dispatch({ t: "falla", falla: { texto: r.error, campo: "concepto" } });
                  })();
                }}
                placeholder="Busca el concepto"
                permiteOtro
                disabled={!editable}
                ayuda={f.concepto ? (fondoCerrado ? `El fondo ${fondo} de este concepto está cerrado: hay que cambiarlo en Configuración, Conceptos.` : fondo ? `Fondo: ${fondos.find((x) => x.codigo === fondo)?.nombre ?? fondo}.` : "No lleva fondo.") : undefined}
              />
              <div className="field">
                <label htmlFor="eg-importe">Importe (Bs)</label>
                <input id="eg-importe" name="importe" className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={err("importe")}
                  aria-describedby={desc("importe", "eg-importe-h")} onChange={(e) => poner({ importe: e.target.value })} />
                <span id="eg-importe-h" className="hint">Mínimo 0,10.</span>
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
                <CajaBusqueda ref={buscador} etiqueta="Buscar persona" placeholder="Nombre, documento o código" unaPorPersona ocupado={!editable} errorId={falla?.campo === "beneficiario" && modo === "persona" ? "eg-err-ben" : undefined}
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
                <span id="eg-respaldo-h" className="hint">{caja?.banco ? "Número del cheque o de la transferencia, y el de la factura si hay." : "Número de factura o recibo. Si no hay, escribe «sin respaldo»."}</span>
              </div>
            </div>
            {(falla?.campo === "glosa" || falla?.campo === "respaldo" || falla?.campo === "importe" || falla?.campo === "concepto" || falla?.campo === "caja") && <p id="eg-err" className="err" role="alert">{falla.texto}</p>}
          </form>

          <aside className="s-panel panel" aria-label="Egreso">
            {fase === "hecho" && hecho ? (
              <div role="status">
                <div className={hecho.anulado ? "ok-band eg-anulado" : "ok-band"}>
                  <Icono nombre={hecho.anulado ? "triangle-alert" : "check"} /><h2>{hecho.anulado ? "Este egreso está anulado" : "Egreso registrado"}</h2>
                </div>
                <div className="panel-body">
                  {hecho.anulado && <p className="warn-txt">Se registró antes y después se anuló: ya no sale dinero. Si el pago sigue en pie, regístralo de nuevo con «Nuevo egreso».</p>}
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
                    <dt>{caja ? `Saldo de ${caja.nombre}` : "Saldo"}</dt><dd>{caja ? formatearBs(saldo) : "—"}</dd>
                  </dl>
                </div>
                <div className="total"><span className="tl">{caja?.banco ? "Sale del banco" : "Sale de la caja"}</span><span className="tv" aria-live="polite">{importe === null ? "—" : formatearBs(importe)}</span></div>
                <div className="panel-body">
                  {importe !== null && caja && <p className={`eg-quedaria ${falta ? "bad" : ""}`}>{falta ? `Supera el saldo por ${formatearBs(importe - saldo)}.` : `Quedaría ${formatearBs(saldo - importe)}.`}</p>}
                  {dup && (
                    <div className="warn eg-dup" role="alert" id="eg-dup" tabIndex={-1}>
                      <Icono nombre="triangle-alert" />
                      <span>Hoy ya se registró <b className="num">{dup.serie} {numero(dup.numero)}</b> por <b className="num">{formatearBs(aCentavos(dup.total))}</b> a este beneficiario, con este concepto{dup.creado_por_email ? `, registrado por ${dup.creado_por_email}` : ""}. ¿Es otro pago?</span>
                      <button type="button" className="btn" onClick={() => void enviar(true)}>Registrar de todos modos</button>
                      <button type="button" className="enlace" onClick={() => { dispatch({ t: "descarta_aviso" }); foco.current = "eg-importe"; }}>Revisar los datos</button>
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
                      <p role="status">{consulta === "revisando" ? "Comprobando con el servidor si el egreso quedó registrado…"
                        : consulta === "no_registrado" ? "El servidor confirma que este egreso no se registró. Puedes reintentar o descartarlo."
                        : consulta === "entrar" ? "Entra de nuevo con la misma cuenta: el egreso se comprobará solo."
                        : "No se pudo comprobar si el egreso quedó registrado. Vuelve a revisar antes de reintentar; con la misma clave no se duplica."}</p>
                      {consulta !== "entrar" && (
                        <>
                          <button type="button" id="eg-reintentar" className="btn btn-primary btn-big" aria-describedby="eg-falla" disabled={consulta === "revisando"} onClick={() => void enviar(aceptado.current)}>Reintentar</button>
                          {consulta === "no_registrado" && <button type="button" className="btn" onClick={descartar}>Descartar</button>}
                          {consulta === "sin_respuesta" && <button type="button" className="btn" onClick={() => void consultar()}>Volver a revisar</button>}
                        </>
                      )}
                    </div>
                  ) : (
                    <button type="submit" id="eg-registrar" form="eg-form" className="btn btn-primary btn-big" disabled={sinCajas || fase === "enviando"} aria-describedby="eg-falla">
                      {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : importe !== null ? `Registrar egreso de ${formatearBs(importe)}` : "Registrar egreso"}
                    </button>
                  )}
                  <p className="saving-note" role="status">{fase === "enviando" ? "Guardando el egreso, no cierres la página." : ""}</p>
                </div>
              </>
            )}
          </aside>
        </>
      )}

      <div className="eg-lista">
        <div className="sec-head"><h2 id="eg-hoy" className="sec">Egresos de hoy</h2></div>
        {!leido && (
          <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>Lista sin actualizar: los saldos y los egresos de hoy pueden estar desfasados.{" "}
            <button type="button" className="enlace" onClick={() => void refrescar()}>Volver a leer</button></span></p>
        )}
        {errImp && fase !== "hecho" && <p className="err" role="alert">{errImp}</p>}
        <div className="recent" tabIndex={0} role="region" aria-label="Egresos de hoy">
          <table className="tbl" aria-labelledby="eg-hoy">
            <thead><tr><th scope="col">Hora</th><th scope="col">N.º</th><th scope="col">Beneficiario</th><th scope="col" className="col-rec">Concepto</th><th scope="col" className="num">Total</th><th scope="col"><span className="sr">Reimprimir</span></th></tr></thead>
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
                    <td className="num">{r.moneda === "USD" ? "USD" : "Bs"} {formatearMonto(aCentavos(Number(r.total)))}</td>
                    <td>{!soloLectura && <button type="button" className="enlace" disabled={imprimiendo} aria-label={`Reimprimir ${r.serie} ${numero(r.numero)}`} onClick={() => void imprimir(r.operacion_id)}><Icono nombre="printer" /></button>}
                      {!soloLectura && !r.anulado && <> <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${r.serie} ${numero(r.numero)}`} onClick={() => setAnular(r.operacion_id)}>Anular</button></>}</td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
        <div style={{ marginTop: "1rem" }}>
        <div className="sec-head"><h2 className="sec">Egresos por período</h2></div>
        <div className="frm-campos" style={{ marginBottom: "0.5rem" }}>
          <div className="field"><label htmlFor="eg-desde">Desde</label><input id="eg-desde" type="date" className="input" value={desde} onChange={(e) => setDesde(e.target.value)} /></div>
          <div className="field"><label htmlFor="eg-hasta">Hasta</label><input id="eg-hasta" type="date" className="input" value={hasta} onChange={(e) => setHasta(e.target.value)} /></div>
          <div className="field"><label htmlFor="eg-concepto-filtro">Concepto</label>
            <select id="eg-concepto-filtro" className="input" value={conceptoFiltro} onChange={(e) => setConceptoFiltro(e.target.value)}>
              <option value="">Todos los conceptos</option>
              {Array.from(new Set((listaPeriodo ?? []).map((r) => r.concepto))).sort().map((c) => <option key={c} value={c}>{c}</option>)}
            </select>
          </div>
          <button type="button" className="btn" disabled={cargandoPeriodo || !desde || !hasta} onClick={() => void consultarPeriodo()}>{cargandoPeriodo ? "Consultando…" : "Consultar"}</button>
          {listaPeriodo && listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && <button type="button" className="btn" onClick={() => imprimirComo("reporte")}>Exportar PDF</button>}
          {listaPeriodo && listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && <a className="btn" href={`/egresos/excel?desde=${encodeURIComponent(desde)}&hasta=${encodeURIComponent(hasta)}${conceptoFiltro ? `&concepto=${encodeURIComponent(conceptoFiltro)}` : ""}`} target="_blank" rel="noreferrer">Exportar Excel</a>}
        </div>
        {listaPeriodo && (
          <>
            <div className="recent" tabIndex={0} role="region" aria-label="Egresos por período">
              <table className="tbl">
                <thead><tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Beneficiario</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Total</th></tr></thead>
                <tbody>
                  {!gruposPeriodo || gruposPeriodo.length === 0 ? <tr><td colSpan={5} className="vacio">Sin egresos en el período.</td></tr>
                    : gruposPeriodo.map((g) => (
                      <Fragment key={g.concepto}>
                        <tr className="rep-grupo">
                          <td colSpan={3} className="cut"><b>{g.concepto}</b></td>
                          <td className="num"><b>{g.cantidad}</b></td>
                          <td className="num"><b>{formatearMonto(g.total)}</b></td>
                        </tr>
                        {g.items.slice().sort((a, b) => new Date(a.created_at).getTime() - new Date(b.created_at).getTime()).map((r) => (
                          <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                            <td className="num">{new Date(r.created_at).toLocaleDateString("es-BO", { timeZone: "America/La_Paz" })}</td>
                            <td className="num">{r.serie} {String(r.numero).padStart(6, "0")}</td>
                            <td className="cut" title={r.beneficiario ?? undefined}>{r.beneficiario ?? "—"}</td>
                            <td className="num">{r.cantidad ?? 1}</td>
                            <td className="num">{r.moneda === "USD" ? "USD" : "Bs"} {formatearMonto(aCentavos(Number(r.total)))}</td>
                          </tr>
                        ))}
                      </Fragment>
                    ))}
                </tbody>
              </table>
            </div>
            {listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && (
              <p style={{ marginTop: "0.5rem", fontWeight: 700 }}>Total egresos Bs: {formatearMonto(totalPeriodoCentavos)}</p>
            )}
          </>
        )}
        </div>
      </div>
      {listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && (
        <div className="ingresos-reporte rep-hoja rep-v">
          <header className="rep-cab">
            <img src="/logo-sindicato.png" alt="Sindicato" style={{ height: 40 }} />
            <div>
              <p className="rep-org">Sindicato Tiquipaya</p>
              <h2 className="rep-titulo">Egresos por período</h2>
              <p className="rep-periodo">Desde {desde} hasta {hasta}{conceptoFiltro ? ` · Concepto: ${conceptoFiltro}` : ""}</p>
            </div>
          </header>
          <table className="rep-tbl">
            <thead><tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Beneficiario</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Total</th></tr></thead>
            <tbody>
              {gruposPeriodo!.map((g) => (
                <Fragment key={g.concepto}>
                  <tr className="rep-grupo"><th scope="colgroup" colSpan={3}>{g.concepto}</th><td className="num"><b>{g.cantidad}</b></td><td className="num"><b>{formatearMonto(g.total)}</b></td></tr>
                  {g.items.slice().sort((a, b) => new Date(a.created_at).getTime() - new Date(b.created_at).getTime()).map((r) => (
                    <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                      <td className="mono">{new Date(r.created_at).toLocaleDateString("es-BO", { timeZone: "America/La_Paz" })}</td>
                      <td className="mono">{r.serie} {String(r.numero).padStart(6, "0")}</td>
                      <td className="cut">{r.beneficiario ?? "—"}</td>
                      <td className="num">{r.cantidad ?? 1}</td>
                      <td className="num">{r.moneda === "USD" ? "USD" : "Bs"} {formatearMonto(aCentavos(Number(r.total)))}</td>
                    </tr>
                  ))}
                </Fragment>
              ))}
            </tbody>
            <tfoot>
              <tr className="rep-total"><th scope="row" colSpan={3}>Total egresos Bs</th><td className="num"></td><td className="num"><b>{formatearMonto(totalPeriodoCentavos)}</b></td></tr>
            </tfoot>
          </table>
        </div>
      )}
      <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)} alAnular={(ids) => { ids.forEach((id) => dispatch({ t: "anulado", id })); void refrescar(); }} />
      {paraImprimir && <RecibosImpresos recibos={paraImprimir} ajuste={ajuste} />}
    </div>
  );
}
