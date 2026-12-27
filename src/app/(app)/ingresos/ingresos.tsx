"use client";

import { Fragment, useEffect, useReducer, useRef, useState } from "react";
import Link from "next/link";
import { flushSync } from "react-dom";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { Combobox, type OpcionCombo } from "@/components/combobox";
import { AnularRecibos } from "@/components/anular-recibos";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { RecibosImpresos, useAjuste } from "@/components/recibos-impresos";
import { salir } from "@/lib/acciones-sesion";
import { formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { entradaAEnviar, fondoAEnviar, validarIngreso, VACIA_INGRESO, type EntradaIngreso } from "@/lib/ingresos-entrada";
import type { ReciboImpreso } from "@/lib/impresion";
import { escribe, soloMira, type Rol } from "@/lib/menu";
import { imprimirRecibos } from "../cobrar/acciones";
import { INICIAL, siguiente } from "@/lib/envio-estado";
import { almacenDeSesion, borrarPendiente, guardarPendiente, leerPendiente, type Referencia } from "@/lib/envio-pendiente";
import { consultarIngreso, consultarRequisitos, crearConceptoRapido, leerIngresos, leerIngresosPeriodo, obtenerTasaBCB, registrarIngreso, type Ingreso, type Requisitos } from "./acciones";
import { esRequisitoPago, REQUISITOS, type Requisito } from "@/lib/conceptos";
import { imprimirComo } from "@/lib/imprimir";
import { llaveDe } from "@/lib/contingencia";
import { useFijarPapel, usePapel } from "../caja/contingencia/papel";
import { tasaTexto } from "@/lib/tesoreria-entrada";
import type { Tasa } from "../ahorros/datos";

// precio en centavos (null si el concepto es de importe libre); libre: la persona escribe el importe.
export type Concepto = { codigo: string; nombre: string; fondo: string | null; libre: boolean; precio: number | null; exigePersona: boolean; requisito: Requisito | null };
export type Fondo = { codigo: string; nombre: string };
export type Fila = { operacion_id: string; serie: string; numero: number; pagador: string; placa: string | null; concepto: string; total: number; anulado: boolean; created_at: string; moneda: "BOB" | "USD"; cantidad?: number };

// Las fases y sus transiciones viven en src/lib/envio-estado.ts (puro y probado, compartido con /egresos). pendiente: la respuesta se perdió y no sabemos si el
// servidor registró el cobro; la clave se conserva (también en sessionStorage, para sobrevivir a una recarga) hasta preguntar al servidor por ella.
const LLAVE = "ingreso-pendiente";
const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });
const numero = (n: number) => String(n).padStart(6, "0");
// El servidor pide «recargar» y la pantalla ya lo hizo sola: se quita esa frase de su mensaje.
const sinRecarga = (m: string) => m.replace(/[:.]?\s*Recarga los datos( y (vuelve a registrar|elige otro))?\.?/i, "").trim();

const monto = (centavos: number, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(centavos)}`;

type Datos = { conceptos: Concepto[]; fondos: Fondo[]; lista: Fila[]; tasa: Tasa };

export function Ingresos({ usuario, rol, inicial }: { usuario: string; rol: Rol; inicial: Datos | null }) {
  const papel = usePapel(); // recibo del talonario de contingencia
  const llave = llaveDe(LLAVE, papel);
  // Todo lo que viene del servidor vive en el estado y se relee con una acción, no con router.refresh(): si esa lectura falla, la pantalla (y la clave de un envío pendiente) no se pierde.
  const [datos, setDatos] = useState<Datos>(inicial ?? { conceptos: [], fondos: [], lista: [], tasa: { fecha: "", valor: null, ultima: null } });
  const { conceptos, fondos, lista, tasa } = datos;
  const [leido, setLeido] = useState(inicial !== null); // false = la última lectura falló: lo que se ve puede estar desfasado
  const [f, setF] = useState<EntradaIngreso>(VACIA_INGRESO);
  const [modo, setModo] = useState<"buscar" | "nombre">("buscar");
  const [persona, setPersona] = useState<Referencia | null>(null);
  const [est, dispatch] = useReducer(siguiente, INICIAL);
  const fase = est.fase;
  useFijarPapel(fase === "enviando" || fase === "pendiente");
  const falla = est.fase === "edicion" || est.fase === "pendiente" ? est.falla : null;
  const dup = est.fase === "edicion" ? est.dup : null;
  const consulta = est.fase === "pendiente" ? est.consulta : null;
  const hecho = est.fase === "hecho" ? est.hecho : null;
  const [paraImprimir, setParaImprimir] = useState<ReciboImpreso[] | null>(null);
  const [imprimiendo, setImprimiendo] = useState(false);
  const [errImp, setErrImp] = useState("");
  const [ajuste] = useAjuste();
  const clave = useRef<string | null>(null); // una por cobro pretendido: se conserva en los reintentos y se renueva si cambia algo
  const enVuelo = useRef(false);
  const aceptado = useRef(false);
  const buscador = useRef<ControlBusqueda>(null);
  const foco = useRef<string | null>(null); // id a enfocar después del próximo render (antes el campo puede seguir deshabilitado o no existir)
  const formRef = useRef<HTMLFormElement>(null);

  const concepto = conceptos.find((c) => c.codigo === f.concepto) ?? null;
  const editable = est.fase === "edicion" && !est.recargando;
  const aux = rol === "AUX";
  const soloLectura = soloMira(rol);
  const [anular, setAnular] = useState<string | null>(null); // operación del ingreso que se anula
  const [desde, setDesde] = useState("");
  const [hasta, setHasta] = useState("");
  const [conceptoFiltro, setConceptoFiltro] = useState("");
  const [listaPeriodo, setListaPeriodo] = useState<Fila[] | null>(null);
  const [cargandoPeriodo, setCargandoPeriodo] = useState(false);
  const [tasaBcb, setTasaBcb] = useState<number | null>(null);
  const [tasaBcbActualizada, setTasaBcbActualizada] = useState<Date | null>(null);
  const libre = concepto?.libre === true; // solo en un concepto de importe libre se elige el fondo; con tarifa se aplica el del concepto (lo exige el servidor)
  // En dólares, solo lo que no tiene precio fijo. Si la lectura de la tasa falló no se bloquea: la base lo rechaza con su propio mensaje.
  const moneda = est.fase === "edicion" && !libre ? "BOB" : f.moneda; // el concepto pudo pasar a tener precio con la pantalla abierta
  const enDolares = moneda === "USD";
  // Al cobrar en dólares se convierte a bolivianos con la tasa BCB del día: se necesita esa tasa.
  const faltaTasa = enDolares && tasaBcb === null;
  // Concepto con tarifa: el total se muestra, no se escribe. Se calcula mientras se edita; en cualquier otra fase vale lo que se envió (no cambia si el catálogo se relee).
  const derivado = concepto && !concepto.libre && concepto.precio !== null && /^\d{1,3}$/.test(f.cantidad) ? concepto.precio * Number(f.cantidad) : null;
  const importeTxt = est.fase === "edicion" && concepto && !concepto.libre ? (derivado === null ? "" : (derivado / 100).toFixed(2)) : f.importe;
  const elige = libre && !aux; // AUX nunca elige fondo: el servidor le exige el del concepto
  const fondoSel = fondoAEnviar(elige, f.fondo, concepto?.fondo ?? null);
  // Cuota sindical y Pro-Canastón: se cobra una gestión por recibo y se avisa si el socio ya la pagó. Una multa avisa si hay deudas de multa.
  const req = concepto?.requisito ?? null;
  const pide = esRequisitoPago(req) ? req : null;
  const dePagador = `${f.vehiculo}|${f.persona}`;
  const [consultado, setConsultado] = useState<{ de: string; r: Requisitos | null } | null>(null);
  const [intento, setIntento] = useState(0);
  const socio = consultado?.de === dePagador ? consultado.r : undefined; // undefined: consultando; null: no se pudo
  const actual = consultado?.r?.gestion ?? null;
  const gestionSel = pide ? f.gestion || String(actual ?? "") : "";
  const yaPago = pide && (f.vehiculo || f.persona) ? socio?.pagados.find((x) => x.requisito === pide && String(x.gestion) === gestionSel) : undefined;
  const pagado = (g: number) => socio?.pagados.find((x) => x.requisito === pide && x.gestion === g);
  // Del 28 al 31 de diciembre ya se propone la gestión siguiente: que no se olvide la que termina.
  const debeAnterior = pide && socio && socio.anterior_en_sistema && (f.vehiculo || f.persona) && !pagado(socio.gestion - 1) && gestionSel !== String(socio.gestion - 1) ? socio.gestion - 1 : null;
  useEffect(() => {
    if (!req) return;
    let vigente = true;
    consultarRequisitos(f.vehiculo, f.persona)
      .then((r) => { if (vigente) setConsultado({ de: `${f.vehiculo}|${f.persona}`, r }); })
      .catch((e) => { unstable_rethrow(e); if (vigente) setConsultado({ de: `${f.vehiculo}|${f.persona}`, r: null }); });
    return () => { vigente = false; };
  }, [req, f.vehiculo, f.persona, datos, intento]); // «datos»: tras cobrar o un rechazo se vuelve a preguntar

  // Tasa del dólar del BCB: se consulta al elegir dólares y se actualiza cada 5 minutos.
  useEffect(() => {
    if (!enDolares) return;
    let vivo = true;
    const leer = () => { obtenerTasaBCB().then((v) => { if (vivo) { setTasaBcb(v); setTasaBcbActualizada(new Date()); } }); };
    leer();
    const id = setInterval(leer, 5 * 60 * 1000);
    return () => { vivo = false; clearInterval(id); };
  }, [enDolares]);
  // Al cobrar en dólares, se convierte a bolivianos con la tasa BCB antes de registrar: el cobro queda en Bs.
  const importeConvertido = enDolares && tasaBcb !== null ? ((parsearMonto(importeTxt) ?? 0) / 100) * tasaBcb : null;
  const importeEnvio = importeConvertido !== null ? importeConvertido.toFixed(2) : importeTxt;
  const monedaEnvio = enDolares ? "BOB" : moneda;
  const fe = entradaAEnviar(est.fase === "edicion", f, { ...f, moneda: monedaEnvio, importe: importeEnvio, cantidad: concepto?.libre || pide ? "1" : f.cantidad, fondo: fondoSel, gestion: gestionSel });
  const v = validarIngreso(fe);
  const importe = v.ok ? v.importe : parsearMonto(importeTxt);
  // Si el concepto trae fondo, el registro lo usa aunque no se elija otro: por eso no se ofrece «Sin fondo» y lo que se ve es lo que se registra.
  const fondoConcepto = concepto?.fondo ?? null;
  const fondoVigente = fondoConcepto !== null && fondos.some((x) => x.codigo === fondoConcepto);

  function poner(cambio: Partial<EntradaIngreso>) {
    clave.current = null; // otros datos = otro cobro
    dispatch({ t: "edita" });
    setF((a) => ({ ...a, ...cambio }));
  }

  function elegirConcepto(codigo: string) {
    const c = conceptos.find((x) => x.codigo === codigo);
    poner({ concepto: codigo, cantidad: "1", importe: "", gestion: "", moneda: "BOB", fondo: c?.fondo && fondos.some((x) => x.codigo === c.fondo) ? c.fondo : "" });
  }

  function pedirFoco(campo?: string) {
    foco.current = campo === "pagador" && modo === "buscar" ? "buscador" : campo ? `in-${campo}` : "in-falla";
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
  async function consultarPeriodo() {
    if (!desde || !hasta) return;
    setCargandoPeriodo(true);
    try {
      const r = await leerIngresosPeriodo(desde, hasta);
      if (r.ok) { setListaPeriodo(r.lista); setConceptoFiltro(""); }
      else setListaPeriodo(null);
    } finally {
      setCargandoPeriodo(false);
    }
  }

  async function refrescar(): Promise<Datos | null> {
    try {
      const r = await leerIngresos(papel?.fecha);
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

  async function enviar(aceptar: boolean) {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente") || (fase === "edicion" && faltaTasa)) return;
    // Un reintento envía lo guardado (fe ya trae lo enviado: fuera de «edicion» el importe no se recalcula).
    const val = validarIngreso(fe);
    if (!val.ok) {
      dispatch({ t: "falla", falla: { texto: val.error, campo: val.campo } });
      pedirFoco(val.campo);
      return;
    }
    if (fase === "edicion" && concepto?.exigePersona && !fe.vehiculo && !fe.persona) {
      dispatch({ t: "falla", falla: { texto: "Este concepto exige un socio o un vehículo: búscalo por placa o nombre.", campo: "pagador" } });
      pedirFoco("pagador");
      return;
    }
    // Solo al editar: en «pendiente» el reductor ignora «falla» y Reintentar no haría nada; ahí decide el servidor.
    if (fase === "edicion" && fondoConcepto && !fe.fondo) {
      dispatch({ t: "falla", falla: { texto: fondoVigente ? "Elige el fondo." : `El fondo ${fondoConcepto} de este concepto ya no está vigente. ${elige ? "Elige otro fondo." : "Avisa a Contabilidad."}`, campo: elige ? "fondo" : undefined } });
      pedirFoco(elige ? "fondo" : undefined);
      return;
    }
    if (fase === "edicion" && pide) {
      const falta = !fe.vehiculo && !fe.persona ? { texto: `${REQUISITOS[pide]}: se cobra a un socio, búscalo por placa o nombre.`, campo: "pagador" }
        : !fe.gestion ? { texto: "No se pudo leer la gestión. Vuelve a consultar.", campo: "gestion" }
        : yaPago ? { texto: `Este socio ya pagó la gestión ${fe.gestion}.`, campo: "gestion" } : null;
      if (falta) {
        dispatch({ t: "falla", falla: falta });
        pedirFoco(falta.campo);
        return;
      }
    }
    const desdePendiente = fase === "pendiente";
    enVuelo.current = true;
    aceptado.current = aceptar;
    if (!desdePendiente) setF((a) => ({ ...a, moneda: fe.moneda, importe: fe.importe, cantidad: fe.cantidad, fondo: fe.fondo, gestion: fe.gestion })); // lo que se envía queda fijo mientras no haya respuesta
    dispatch({ t: "envia" });
    clave.current ??= crypto.randomUUID();
    // Antes de enviar: si la respuesta se pierde y la pestaña se recarga, la clave sigue disponible para preguntar por ella.
    guardarPendiente(almacenDeSesion(), llave, { usuario, clave: clave.current, entrada: fe, aceptado: aceptar, persona });
    let r;
    try {
      r = await registrarIngreso(clave.current, fe, aceptar, papel);
    } catch (e) {
      enVuelo.current = false;
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar, no es un corte de red
      return sinRespuesta("No hay respuesta del servidor.");
    }
    if (r.ok) {
      enVuelo.current = false;
      return registrado(r.ingreso);
    }
    if (r.motivo === "servicio") {
      enVuelo.current = false;
      return sinRespuesta("El servicio no respondió.");
    }
    if (desdePendiente && (r.motivo === "sesion" || r.motivo === "permiso")) {
      // El envío anterior pudo haberse registrado: no se descarta nada; se vuelve a entrar y la pantalla lo comprueba con la misma clave.
      enVuelo.current = false;
      dispatch({ t: "sin_respuesta", falla: { texto: r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso. El cobro puede haberse registrado: al volver a entrar, esta pantalla lo comprueba." : "Tu cuenta ya no tiene permiso para este cobro. Puede haberse registrado: entra con otra cuenta o pide permiso, y esta pantalla lo comprueba.", sesion: true } });
      dispatch({ t: "consulta", consulta: "entrar" });
      return;
    }
    if (desdePendiente) {
      // Con una clave ya enviada, un rechazo (incluido «la clave ya se usó con otros datos») no prueba que no se registró: la clave se conserva y se comprueba.
      enVuelo.current = false;
      void refrescar();
      return sinRespuesta("El servidor no aceptó el reintento.");
    }
    borrarPendiente(almacenDeSesion(), llave); // el servidor respondió: este envío no se registró
    if (r.motivo === "duplicado") {
      enVuelo.current = false;
      dispatch({ t: "duplicado", previo: r.previo });
      foco.current = "in-dup";
      return;
    }
    const campo = r.motivo === "entrada" ? r.campo : r.motivo === "sin_tasa" ? "moneda" : undefined;
    if (r.motivo === "recargar") {
      // El formulario queda bloqueado hasta terminar de releer: así lo que llega no pisa lo que la persona esté cambiando.
      clave.current = null; // datos nuevos = cobro nuevo
      dispatch({ t: "rechazado", recargando: true, falla: { texto: `${sinRecarga(r.mensaje ?? "El catálogo cambió.")}. Ya se actualizaron los datos: revisa el total y vuelve a registrar.` } });
      const n = await refrescar();
      const nuevo = n?.conceptos.find((c) => c.codigo === f.concepto);
      if (n && !nuevo) setF((a) => ({ ...a, concepto: "", importe: "", fondo: "" }));
      else if (nuevo?.fondo && !f.fondo && n?.fondos.some((x) => x.codigo === nuevo.fondo)) setF((a) => ({ ...a, fondo: nuevo.fondo ?? "" }));
      enVuelo.current = false;
      pedirFoco();
      dispatch({ t: "recargada" });
      return;
    }
    enVuelo.current = false;
    if (r.motivo === "sesion") dispatch({ t: "rechazado", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso.", sesion: true } });
    else {
      dispatch({ t: "rechazado", falla: { texto: r.mensaje ?? "No se pudo registrar el cobro.", campo } });
      pedirFoco(campo);
    }
    if (r.motivo === "negocio" || r.motivo === "sin_tasa") void refrescar(); // algo pudo cambiar en otro puesto
  }

  function registrado(ingreso: Ingreso) {
    borrarPendiente(almacenDeSesion(), llave);
    dispatch({ t: "registrado", hecho: ingreso });
    void refrescar(); // la lista de hoy
  }

  function sinRespuesta(texto: string) {
    dispatch({ t: "sin_respuesta", falla: { texto: `${texto} El cobro puede haberse registrado.` } });
    foco.current = "in-reintentar";
    void consultar();
  }

  // Pregunta al servidor por la clave (espera si el envío sigue en curso). Solo «no registrado» permite descartar: sin respuesta no se sabe nada.
  async function consultar() {
    if (!clave.current) return;
    dispatch({ t: "consultando" });
    try {
      const r = await consultarIngreso(clave.current);
      if (!r.ok) {
        if (r.motivo === "sesion") dispatch({ t: "consulta", consulta: "entrar", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso. El cobro puede haberse registrado: al volver a entrar, esta pantalla lo comprueba.", sesion: true } });
        else dispatch({ t: "consulta", consulta: "sin_respuesta" });
      } else if (r.ingreso) registrado(r.ingreso);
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
    foco.current = "in-concepto";
  }

  function nuevo() {
    borrarPendiente(almacenDeSesion(), llave);
    clave.current = null;
    dispatch({ t: "nuevo" });
    setErrImp("");
    setF(VACIA_INGRESO);
    setModo("buscar");
    setPersona(null);
    buscador.current?.limpiar();
    foco.current = "buscador";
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
    if (clave.current) return; // un envío en curso o un cobro ya hecho en esta pantalla
    const p = leerPendiente(almacenDeSesion(), llave, usuario, VACIA_INGRESO, ["gestion", "moneda"]);
    if (!p) return;
    clave.current = p.clave;
    aceptado.current = p.aceptado;
    setF(p.entrada);
    setModo(p.entrada.vehiculo || p.entrada.persona ? "buscar" : p.entrada.pagador ? "nombre" : "buscar");
    setPersona(p.persona);
    dispatch({ t: "restaura", falla: { texto: "Esta pantalla se cerró o se recargó mientras se guardaba un cobro. Se comprueba si quedó registrado." } });
    foco.current = "in-reintentar";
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
  const desc = (campo: string, ayuda?: string, idErr = "in-err") => [ayuda, err(campo) && idErr].filter(Boolean).join(" ") || undefined;
  const avisoFondo = fondoConcepto && !fondoVigente ? `El fondo ${fondoConcepto} de este concepto ya no está vigente.${elige ? " Elige otro fondo de la lista." : " Avisa a Contabilidad."}` : null;
  const cantidad = concepto && !concepto.libre && !pide ? Number(f.cantidad) : 1;
  const hechoNombre = hecho ? lista.find((r) => r.operacion_id === hecho.operacion_id) : undefined;
  const listaPeriodoFiltrada = listaPeriodo ? (conceptoFiltro ? listaPeriodo.filter((r) => r.concepto === conceptoFiltro) : listaPeriodo) : null;
  // Agrupado por concepto, como la hoja de trabajo: encabezado por concepto con cantidad de operaciones y total, y luego el detalle.
  const gruposPeriodo = listaPeriodoFiltrada
    ? Object.values(listaPeriodoFiltrada.reduce<Record<string, { concepto: string; items: Fila[]; total: number; cantidad: number }>>((acc, r) => {
        const g = acc[r.concepto] ?? (acc[r.concepto] = { concepto: r.concepto, items: [], total: 0, cantidad: 0 });
        g.items.push(r);
        g.total += aCentavos(r.total);
        g.cantidad += r.cantidad ?? 1;
        return acc;
      }, {})).sort((a, b) => a.concepto.localeCompare(b.concepto))
    : null;
  const totalPeriodoCentavos = (listaPeriodoFiltrada ?? []).reduce((s, r) => s + aCentavos(r.total), 0);

  return (
    <div className={soloLectura ? "eg eg-lectura" : "eg"}>
      {!soloLectura && (
        <>
          <form id="in-form" ref={formRef} className="eg-form frm" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(false); }}>
            {conceptos.length === 0 && leido && <p className="err" role="alert"><Icono nombre="circle-alert" />No hay conceptos de ingreso habilitados para tu rol.</p>}
            <fieldset className="eg-ben" disabled={!editable}>
              <legend>Quién paga</legend>
              <div className="eg-modo" role="radiogroup" aria-label="Cómo indicar quién paga">
                <label><input type="radio" name="in-modo" checked={modo === "buscar"} onChange={() => { setModo("buscar"); poner({ pagador: "" }); }} />Placa o nombre</label>
                <label><input type="radio" name="in-modo" checked={modo === "nombre"} onChange={() => { setModo("nombre"); poner({ vehiculo: "", persona: "" }); setPersona(null); buscador.current?.limpiar(); }} />Otro nombre</label>
              </div>
              {modo === "nombre" ? (
                <div className="field">
                  <label htmlFor="in-pagador" className="sr">Nombre de quien paga</label>
                  <input id="in-pagador" name="pagador" className="input" autoComplete="off" maxLength={200} value={f.pagador} aria-invalid={err("pagador")} aria-describedby={desc("pagador", undefined, "in-err-pag")}
                    placeholder="Nombre de quien paga, por ejemplo un taller o un club" onChange={(e) => poner({ pagador: e.target.value })} />
                </div>
              ) : null}
              <div className="picker" hidden={modo !== "buscar"}>
                <CajaBusqueda ref={buscador} autoFocus etiqueta="Buscar placa, nombre o documento" placeholder="Por ejemplo 4821 o Pérez" ocupado={!editable} errorId={falla?.campo === "pagador" && modo === "buscar" ? "in-err-pag" : undefined}
                  alElegir={(x) => {
                    poner(x.vehiculo_id ? { vehiculo: x.vehiculo_id, persona: "" } : { persona: x.persona_id, vehiculo: "" });
                    setPersona({ nombre: x.nombre, codigo: x.vehiculo_id ? (x.placa_actual ? formatearPlaca(x.placa_actual) : (x.vehiculo_codigo ?? "")) : x.persona_codigo });
                    foco.current = "in-concepto";
                  }}
                  alEditar={() => { poner({ vehiculo: "", persona: "" }); setPersona(null); }} />
                <p className="hint" role="status">{persona ? `Cobra a ${persona.nombre} · ${f.vehiculo ? "Placa" : "Cód."} ${persona.codigo}.` : "Elige de la lista. Con un vehículo paga su titular."}</p>
              </div>
              {falla?.campo === "pagador" && <p id="in-err-pag" className="err" role="alert">{falla.texto}</p>}
            </fieldset>

            <div className="frm-campos eg-fila4">
              <Combobox
                id="in-concepto"
                etiqueta="Concepto"
                opciones={conceptos.map((c) => ({ value: c.codigo, label: `${c.nombre}${c.precio !== null ? ` · ${formatearBs(c.precio)}` : ""}` }))}
                value={f.concepto}
                onChange={(v) => {
                  if (conceptos.some((c) => c.codigo === v)) { elegirConcepto(v); return; }
                  void (async () => {
                    const r = await crearConceptoRapido(v, "ingreso_libre", "IN");
                    if (r.ok) { await refrescar(); poner({ concepto: r.codigo, cantidad: "1", importe: "", gestion: "", moneda: "BOB", fondo: "" }); }
                    else dispatch({ t: "falla", falla: { texto: r.error, campo: "concepto" } });
                  })();
                }}
                placeholder="Busca el concepto"
                permiteOtro
                disabled={!editable}
              />
              {pide && (
                <div className="field">
                  <label htmlFor="in-gestion">Gestión que paga</label>
                  <select id="in-gestion" name="gestion" className="input" value={gestionSel} disabled={!editable} aria-invalid={err("gestion") ?? (fase === "edicion" && yaPago ? true : undefined)} aria-describedby={desc("gestion", "in-gestion-h")}
                    onChange={(e) => poner({ gestion: e.target.value })}>
                    {actual === null ? <option value={gestionSel}>{gestionSel || "…"}</option> : [actual - 1, actual, actual + 1].map((g) => <option key={g} value={g}>{g}</option>)}
                  </select>
                  <span id="in-gestion-h" role="status" className={fase === "edicion" && (yaPago || socio === null) ? "hint hint-alerta" : "hint"}>
                    {fase !== "edicion" ? null : socio === null ? <>No se pudo consultar. <button type="button" className="enlace" onClick={() => setIntento((n) => n + 1)}>Volver a consultar</button></>
                      : !f.vehiculo && !f.persona ? "Elige al socio para ver si ya la pagó."
                      : socio === undefined ? "Consultando…"
                      : yaPago ? `Ya la pagó (${yaPago.recibo ? `recibo ${yaPago.recibo}` : "marcada como pagada antes del sistema"}). No se puede cobrar otra vez.`
                      : "Todavía no la pagó."}
                    {fase === "edicion" && debeAnterior && <b className="kdx-linea">{debeAnterior}: sin pagar.</b>}
                  </span>
                </div>
              )}
              {concepto && !libre && !pide && (
                <div className="field">
                  <label htmlFor="in-cantidad">Cantidad</label>
                  <input id="in-cantidad" name="cantidad" className="input num" inputMode="numeric" autoComplete="off" maxLength={3} value={f.cantidad} readOnly={!editable} aria-invalid={err("cantidad")}
                    aria-describedby={desc("cantidad")} onChange={(e) => poner({ cantidad: e.target.value })} />
                </div>
              )}
              <div className="field">
                <label htmlFor="in-moneda">Moneda</label>
                <select id="in-moneda" name="moneda" className="input" value={libre ? f.moneda : "BOB"} disabled={!editable || !libre} aria-invalid={err("moneda")} aria-describedby={desc("moneda")} onChange={(e) => poner({ moneda: e.target.value })}>
                  <option value="BOB">Bolivianos (Bs)</option>
                  <option value="USD">Dólares (USD)</option>
                </select>
                {enDolares && <span className="hint">Tasa BCB actual: {tasaBcb === null ? "consultando…" : `${tasaTexto(tasaBcb)} Bs por dólar`}</span>}
              </div>
              {libre && (
                <div className="field">
                  <label htmlFor="in-importe">Importe ({enDolares ? "USD" : "Bs"})</label>
                  <input id="in-importe" name="importe" className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={err("importe")}
                    aria-describedby={desc("importe", "in-importe-h")} onChange={(e) => poner({ importe: e.target.value })} />
                  <span id="in-importe-h" className="hint">Lo que entra a la caja. Mínimo 0,10.</span>
                </div>
              )}
              {libre && aux && fondoConcepto && (
                <div className="field">
                  <label htmlFor="in-fondo">Fondo</label>
                  <input id="in-fondo" className="input" readOnly value={[fondoConcepto, fondos.find((x) => x.codigo === fondoConcepto)?.nombre].filter(Boolean).join(" · ")} />
                </div>
              )}
              {elige && (
                <div className="field">
                  <label htmlFor="in-fondo">Fondo</label>
                  <select id="in-fondo" name="fondo" className="input" value={f.fondo} disabled={!editable} aria-invalid={err("fondo") ?? (avisoFondo && !f.fondo ? true : undefined)} aria-describedby={desc("fondo", "in-fondo-h")} onChange={(e) => poner({ fondo: e.target.value })}>
                    {fondoConcepto ? (f.fondo ? null : <option value="">Elige un fondo</option>) : <option value="">Sin fondo</option>}
                    {fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
                  </select>
                  <span id="in-fondo-h" className={avisoFondo ? "hint hint-alerta" : "hint"}>{avisoFondo ?? (!f.concepto ? "El fondo depende del concepto." : fondoConcepto ? "Fondo del concepto. Puedes cambiarlo." : "Este concepto no tiene fondo propio.")}</span>
                </div>
              )}
            </div>
            {/* La región queda fija para que el lector de pantalla anuncie el aviso cuando aparece. */}
            <div role="status" className="eg-vivo">
              {fase === "edicion" && pide === "pro_canaston" && socio?.sin_canaston && <p className="warn-txt">Solo tiene camioneta o volqueta: no recibe Canastón. Se puede cobrar igual.</p>}
              {fase === "edicion" && req === "multa" && !!socio?.multas && (
                <p className="warn-txt">
                  Tiene multas registradas por {formatearBs(aCentavos(socio.multas))}{aux ? ". Si la cobras aquí, la deuda seguirá abierta: su cobro lo registra Contabilidad." : ": cóbralas en Cuentas, o la deuda seguirá abierta."}
                </p>
              )}
            </div>
            {faltaTasa && (
              <p className="err" role="alert"><Icono nombre="circle-alert" /><span>No se pudo obtener la tasa del BCB: sin ella no se convierte el cobro en dólares. Revisa la conexión e intenta de nuevo.</span></p>
            )}
            {!elige && avisoFondo && <p className="err" role="alert"><Icono nombre="circle-alert" />{avisoFondo}</p>}

            <div className="frm-campos">
              <div className="field">
                <label htmlFor="in-glosa">Glosa (opcional)</label>
                <textarea id="in-glosa" name="glosa" className="input eg-glosa" rows={2} maxLength={500} value={f.glosa} readOnly={!editable} aria-invalid={err("glosa")}
                  aria-describedby={desc("glosa", "in-glosa-h")} onChange={(e) => poner({ glosa: e.target.value })} />
                <span id="in-glosa-h" className="hint">Sale en el recibo. Vacía, se imprime el nombre del concepto.</span>
              </div>
              <div className="field">
                <label htmlFor="in-respaldo">Respaldo (opcional)</label>
                <input id="in-respaldo" name="respaldo" className="input" autoComplete="off" spellCheck={false} maxLength={200} value={f.respaldo} readOnly={!editable} aria-invalid={err("respaldo")}
                  aria-describedby={desc("respaldo", "in-respaldo-h")} onChange={(e) => poner({ respaldo: e.target.value })} />
                <span id="in-respaldo-h" className="hint">Un número de documento, si hay. El recibo lo emite el sindicato.</span>
              </div>
            </div>
            {(falla?.campo === "glosa" || falla?.campo === "respaldo" || falla?.campo === "importe" || falla?.campo === "moneda" || falla?.campo === "concepto" || falla?.campo === "cantidad" || falla?.campo === "fondo" || falla?.campo === "gestion") && <p id="in-err" className="err" role="alert">{falla.texto}</p>}
          </form>

          <aside className="s-panel panel" aria-label="Cobro">
            {fase === "hecho" && hecho ? (
              <div role="status">
                <div className={hecho.anulado ? "ok-band eg-anulado" : "ok-band"}>
                  <Icono nombre={hecho.anulado ? "triangle-alert" : "check"} /><h2>{hecho.anulado ? "Este cobro está anulado" : "Cobro registrado"}</h2>
                </div>
                <div className="panel-body">
                  {hecho.anulado && <p className="warn-txt">Se registró antes y después se anuló: ya no entra dinero a la caja. Si el cobro sigue en pie, regístralo de nuevo con «Nuevo cobro».</p>}
                  <dl className="rcpt" aria-label="Recibo emitido">
                    <dt>{hecho.serie} {numero(hecho.numero)}</dt>
                    <dd className="d">{hechoNombre ? `${hechoNombre.pagador}${hechoNombre.placa ? ` · ${formatearPlaca(hechoNombre.placa)}` : ""}` : (persona?.nombre ?? f.pagador)}</dd>
                    <dd className="a">{monto(aCentavos(hecho.total), f.moneda)}</dd>
                  </dl>
                  <button type="button" className="btn btn-primary btn-big" autoFocus disabled={imprimiendo} onClick={() => void imprimir(hecho.operacion_id)}>
                    {imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button>
                  <p className="err" role="alert">{errImp}</p>
                  <button type="button" className="btn" onClick={nuevo}>Nuevo cobro</button>
                </div>
              </div>
            ) : (
              <>
                <div className="panel-body">
                  <dl className="lines" aria-label="Resumen del cobro">
                    <dt>Concepto</dt><dd>{concepto?.nombre ?? "—"}</dd>
                    {concepto && !libre && concepto.precio !== null && <><dt>Precio</dt><dd className="num">{formatearBs(concepto.precio)}{cantidad > 1 ? ` × ${cantidad}` : ""}</dd></>}
                    {pide && <><dt>Gestión</dt><dd className="num">{gestionSel || "—"}</dd></>}
                    {enDolares && <><dt>Tasa BCB (conversión)</dt><dd className="num">{tasaBcb === null ? "Consultando…" : `${tasaTexto(tasaBcb)} Bs por dólar`}</dd></>}
                  </dl>
                </div>
                <div className="total"><span className="tl">A cobrar</span><span className="tv" aria-live="polite">{importe === null || (est.fase === "edicion" && !concepto) ? "—" : monto(importe, monedaEnvio)}</span></div>
                <div className="panel-body">
                  {dup && (
                    <div className="warn eg-dup" role="alert" id="in-dup" tabIndex={-1}>
                      <Icono nombre="triangle-alert" />
                      <span>Hoy ya se registró <b className="num">{dup.serie} {numero(dup.numero)}</b> por <b className="num">{monto(aCentavos(dup.total), f.moneda)}</b> a este pagador con este concepto{dup.creado_por_email ? `, registrado por ${dup.creado_por_email}` : ""}. ¿Es otro cobro?</span>
                      <button type="button" className="btn" onClick={() => void enviar(true)}>Registrar de todos modos</button>
                      <button type="button" className="enlace" onClick={() => { dispatch({ t: "descarta_aviso" }); foco.current = "buscador"; }}>Revisar los datos</button>
                    </div>
                  )}
                  <div className="err" role="alert" id="in-falla" tabIndex={-1}>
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
                      <p role="status">{consulta === "revisando" ? "Comprobando con el servidor si el cobro quedó registrado…"
                        : consulta === "no_registrado" ? "El servidor confirma que este cobro no se registró. Puedes reintentar o descartarlo."
                        : consulta === "entrar" ? "Entra de nuevo con la misma cuenta: el cobro se comprobará solo."
                        : "No se pudo comprobar si el cobro quedó registrado. Vuelve a revisar antes de reintentar; con la misma clave no se duplica."}</p>
                      {consulta !== "entrar" && (
                        <>
                          <button type="button" id="in-reintentar" className="btn btn-primary btn-big" aria-describedby="in-falla" disabled={consulta === "revisando"} onClick={() => void enviar(aceptado.current)}>Reintentar</button>
                          {consulta === "no_registrado" && <button type="button" className="btn" onClick={descartar}>Descartar</button>}
                          {consulta === "sin_respuesta" && <button type="button" className="btn" onClick={() => void consultar()}>Volver a revisar</button>}
                        </>
                      )}
                    </div>
                  ) : (
                    <button type="submit" id="in-registrar" form="in-form" className="btn btn-primary btn-big" disabled={conceptos.length === 0 || fase === "enviando" || faltaTasa} aria-describedby="in-falla">
                      {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : importe !== null && concepto ? `Cobrar ${monto(importe, monedaEnvio)}` : "Cobrar"}
                    </button>
                  )}
                  <p className="saving-note" role="status">{fase === "enviando" ? "Guardando el cobro, no cierres la página." : ""}</p>
                </div>
              </>
            )}
          </aside>
        </>
      )}

      <div className="eg-lista">
        <div className="sec-head"><h2 id="in-hoy" className="sec">{aux ? "Mis cobros de hoy" : "Ingresos de hoy"}</h2></div>
        {!leido && (
          <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>Lista sin actualizar: lo de hoy y los precios pueden estar desfasados.{" "}
            <button type="button" className="enlace" onClick={() => void refrescar()}>Volver a leer</button></span></p>
        )}
        {errImp && fase !== "hecho" && <p className="err" role="alert">{errImp}</p>}
        <div className="recent" tabIndex={0} role="region" aria-label={aux ? "Mis cobros de hoy" : "Ingresos de hoy"}>
          <table className="tbl" aria-labelledby="in-hoy">
            <thead><tr><th scope="col">Hora</th><th scope="col">N.º</th><th scope="col">Pagador</th><th scope="col" className="col-rec">Concepto</th><th scope="col" className="num">Total</th><th scope="col"><span className="sr">Reimprimir</span></th></tr></thead>
            <tbody>
              {lista.length === 0 ? <tr><td colSpan={6} className="vacio">Todavía no se registró ningún cobro hoy.</td></tr>
                : lista.map((r) => (
                  <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                    <td className="num">{hora(r.created_at)}</td>
                    <td className="num">{r.serie} {numero(r.numero)}</td>
                    <td className="cut" title={r.pagador}>
                      <div className="eg-celda"><span className="eg-nom">{r.pagador}{r.placa ? ` · ${formatearPlaca(r.placa)}` : ""}</span>{r.anulado && <span className="tag-void">Anulado</span>}</div>
                    </td>
                    <td className="cut col-rec" title={r.concepto}>{r.concepto}</td>
                    <td className="num">{monto(aCentavos(r.total), r.moneda)}</td>
                    <td>{!soloLectura && <button type="button" className="enlace" disabled={imprimiendo} aria-label={`Reimprimir ${r.serie} ${numero(r.numero)}`} onClick={() => void imprimir(r.operacion_id)}><Icono nombre="printer" /></button>}
                      {escribe(rol) && !r.anulado && <> <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${r.serie} ${numero(r.numero)}`} onClick={() => setAnular(r.operacion_id)}>Anular</button></>}</td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
        <div style={{ marginTop: "1rem" }}>
        <div className="sec-head"><h2 className="sec">Otros ingresos por período</h2></div>
        <div className="frm-campos" style={{ marginBottom: "0.5rem" }}>
          <div className="field"><label htmlFor="in-desde">Desde</label><input id="in-desde" type="date" className="input" value={desde} onChange={(e) => setDesde(e.target.value)} /></div>
          <div className="field"><label htmlFor="in-hasta">Hasta</label><input id="in-hasta" type="date" className="input" value={hasta} onChange={(e) => setHasta(e.target.value)} /></div>
          <div className="field"><label htmlFor="in-concepto-filtro">Concepto</label>
            <select id="in-concepto-filtro" className="input" value={conceptoFiltro} onChange={(e) => setConceptoFiltro(e.target.value)}>
              <option value="">Todos los conceptos</option>
              {Array.from(new Set((listaPeriodo ?? []).map((r) => r.concepto))).sort().map((c) => <option key={c} value={c}>{c}</option>)}
            </select>
          </div>
          <button type="button" className="btn" disabled={cargandoPeriodo || !desde || !hasta} onClick={() => void consultarPeriodo()}>{cargandoPeriodo ? "Consultando…" : "Consultar"}</button>
          {listaPeriodo && listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && <button type="button" className="btn" onClick={() => imprimirComo("reporte")}>Exportar PDF</button>}
          {listaPeriodo && listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && <a className="btn" href={`/ingresos/excel?desde=${encodeURIComponent(desde)}&hasta=${encodeURIComponent(hasta)}${conceptoFiltro ? `&concepto=${encodeURIComponent(conceptoFiltro)}` : ""}`} target="_blank" rel="noreferrer">Exportar Excel</a>}
        </div>
        {listaPeriodo && (
          <>
          <div className="recent" tabIndex={0} role="region" aria-label="Otros ingresos por período">
            <table className="tbl">
              <thead><tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Pagador</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Total</th></tr></thead>
              <tbody>
                {!gruposPeriodo || gruposPeriodo.length === 0 ? <tr><td colSpan={5} className="vacio">Sin ingresos en el período.</td></tr>
                  : gruposPeriodo.map((g) => (
                    <Fragment key={g.concepto}>
                      <tr key={`g-${g.concepto}`} className="rep-grupo">
                        <td colSpan={3} className="cut"><b>{g.concepto}</b></td>
                        <td className="num"><b>{g.cantidad}</b></td>
                        <td className="num"><b>{formatearBs(g.total)}</b></td>
                      </tr>
                      {g.items
                        .slice()
                        .sort((a, b) => new Date(a.created_at).getTime() - new Date(b.created_at).getTime())
                        .map((r) => (
                          <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                            <td className="num">{new Date(r.created_at).toLocaleDateString("es-BO", { timeZone: "America/La_Paz" })}</td>
                            <td className="num">{r.serie} {String(r.numero).padStart(6, "0")}</td>
                            <td className="cut" title={r.pagador}>{r.pagador}</td>
                            <td className="num">{r.cantidad ?? 1}</td>
                            <td className="num">{monto(aCentavos(r.total), r.moneda)}</td>
                          </tr>
                        ))}
                    </Fragment>
                  ))}
              </tbody>
            </table>
          </div>
          {listaPeriodoFiltrada && listaPeriodoFiltrada.length > 0 && (
            <p style={{ marginTop: "0.5rem", fontWeight: 700 }}>Venta total de servicio Bs: {formatearBs(totalPeriodoCentavos)}</p>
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
              <h2 className="rep-titulo">Otros ingresos por período</h2>
              <p className="rep-periodo">Desde {desde} hasta {hasta}{conceptoFiltro ? ` · Concepto: ${conceptoFiltro}` : ""}</p>
            </div>
          </header>
          <table className="rep-tbl">
            <thead><tr><th scope="col">Fecha</th><th scope="col">N.º</th><th scope="col">Pagador</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Total Bs</th></tr></thead>
            <tbody>
              {gruposPeriodo!.map((g) => (
                <Fragment key={g.concepto}>
                  <tr className="rep-grupo"><th scope="colgroup" colSpan={3}>{g.concepto}</th><td className="num"><b>{g.cantidad}</b></td><td className="num"><b>{formatearBs(g.total)}</b></td></tr>
                  {g.items.slice().sort((a, b) => new Date(a.created_at).getTime() - new Date(b.created_at).getTime()).map((r) => (
                    <tr key={r.operacion_id} className={r.anulado ? "void" : undefined}>
                      <td className="mono">{new Date(r.created_at).toLocaleDateString("es-BO", { timeZone: "America/La_Paz" })}</td>
                      <td className="mono">{r.serie} {String(r.numero).padStart(6, "0")}</td>
                      <td className="cut">{r.pagador}</td>
                      <td className="num">{r.cantidad ?? 1}</td>
                      <td className="num">{monto(aCentavos(r.total), r.moneda)}</td>
                    </tr>
                  ))}
                </Fragment>
              ))}
            </tbody>
            <tfoot>
              <tr className="rep-total"><th scope="row" colSpan={3}>Venta total de servicio Bs</th><td className="num"></td><td className="num"><b>{formatearBs(totalPeriodoCentavos)}</b></td></tr>
            </tfoot>
          </table>
        </div>
      )}
      {escribe(rol) && <AnularRecibos destino={anular ? { operacion: anular } : null} alCerrar={() => setAnular(null)} alAnular={(ids) => { ids.forEach((id) => dispatch({ t: "anulado", id })); void refrescar(); }} />}
      {paraImprimir && <RecibosImpresos recibos={paraImprimir} ajuste={ajuste} />}
    </div>
  );
}
