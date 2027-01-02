"use client";

import Link from "next/link";
import { Fragment, useEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { formatearPlaca, type Fila, type Suyos } from "@/lib/buscar";
import { aBs, aCentavos, formatearBs, formatearMonto, parsearMonto, totalCobro, vuelto } from "@/lib/dinero";
import { formatearFecha } from "@/lib/buscar";
import { faltanDias } from "@/lib/plazos";
import { MesesCamioneta } from "./meses";
import { gestionBase, PAGADA_ANTES, alternar, conExigidas, estaPagada, intentoCobro, listaSemanas, marcarPendientes, seleccionable, seleccionInicial, porMeses, alternarMes, siguienteMes, type Mes, type Semana } from "@/lib/semanas";
import { cobroAEnviar, lineasDeEnvio, lineasDeFrecuencias, lineasDeHojas, tituloNivelacion } from "@/lib/cobro-envio";
import type { EnvioCobro } from "@/lib/cobro-entrada";
import { anualElegida, cuantas, cuentaDeSemanas, detalleDeRecibo, fraseRetorno, motivoBloqueo, motivoSinCobro, textoAnterior, vistaCobro, type DatosCobro, type Modo } from "@/lib/cobro-vehiculo";
import { escribe, type Rol } from "@/lib/menu";
import { ayudaAhorro, campoAhorro, habitualDeAtrasadas, habitualPropuesto, porSemana, semanasDeAhorro, textoAhorro } from "@/lib/ahorro-habitual";
import { guardarHabitual } from "../ahorros/habitual/acciones";
import { salir } from "@/lib/acciones-sesion";
import type { ReciboImpreso } from "@/lib/impresion";
import { AnularRecibos } from "@/components/anular-recibos";
import { estadoCobro, marcarAnulados } from "@/lib/anulacion";
import { RecibosImpresos } from "@/components/recibos-impresos";
import { cobrar as enviarCobro, cobroDeVehiculo, imprimirRecibos, ultimosCobros, type Cobro, type Reciente } from "./acciones";
import { imprimirComo } from "@/lib/imprimir";
import { AvisoNivelacion } from "./aviso-nivelacion";
import { Gestiones } from "./gestiones";
import { useFijarPapel, usePapel } from "../caja/contingencia/papel";
import { EntraA, useCajas } from "../caja/entra-a";
import { cajaElegida, type CajaCobro } from "@/lib/cajas-cobro";

type Carga = "cargando" | "ok" | "servicio" | "sesion" | "permiso";
// pendiente: la respuesta se perdió y no sabemos si el servidor registró el cobro; la clave se conserva y todo queda bloqueado.
type Fase = "edicion" | "enviando" | "pendiente" | "hecho";
type Falla = { texto: string; sesion?: boolean };
type Papel = "recibo" | "hoja";

const hora = (iso: string) => new Date(iso).toLocaleTimeString("es-BO", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "America/La_Paz" });

export function Cobro({ elegida, rol, conAhorro, alNuevo, alOcupado, alEscrito, alSuyos }: {
  elegida: Fila | null; rol: Rol; conAhorro: boolean; alNuevo: () => void; alOcupado: (ocupado: boolean) => void;
  alEscrito: (escrito: boolean) => void; alSuyos: (s: Suyos) => void;
}) {
  const puedeAnular = escribe(rol);
  const papel = usePapel(); // recibo del talonario de contingencia
  const vehiculo = elegida?.vehiculo_id ?? null;
  const [carga, setCarga] = useState<Carga>(vehiculo ? "cargando" : "ok");
  const [datos, setDatos] = useState<DatosCobro | null>(null);
  const baja = datos ? datos.baja : !papel && !!elegida?.baja_fecha; // con el talonario, si ya estaba de baja ese día
  const [sel, setSel] = useState<Set<string>>(new Set());
  const [nivelando, setNivelando] = useState(false); // se cobra la nivelación aunque no bloquee
  const [enviado, setEnviado] = useState<EnvioCobro | null>(null); // lo que se mandó la primera vez: fuera de edición, el panel y los reintentos lo usan tal cual
  const [ahorroManual, setAhorroManual] = useState<string | null>(null); // lo escrito a mano para este cobro; null: se propone lo habitual
  const [nivManual, setNivManual] = useState<string | null>(null); // lo mismo, para el ahorro de las semanas atrasadas
  const [precioEscrito, setPrecioEscrito] = useState<{ de: string; texto: string } | null>(null); // lo escrito en «Precio» y para qué cobro; vacío: la tarifa
  const [fijo, setFijo] = useState<{ de: string; actual: string; niv: string } | null>(null); // lo que se veía al guardar el habitual, para esas semanas
  const [avisoHabitual, setAvisoHabitual] = useState<{ ok?: string; error?: string; quitado?: boolean }>({});
  const [guardandoHabitual, setGuardandoHabitual] = useState(false);
  const precioRef = useRef<HTMLInputElement>(null);
  const ahorroRef = useRef<HTMLInputElement>(null);
  const guardarHabitualRef = useRef<HTMLButtonElement>(null);
  const quitarHabitualRef = useRef<HTMLButtonElement>(null);
  const tocado = useRef(false); // la cajera cambió algo de este cobro (semanas, ahorro, precio, caja)
  const [efectivoTxt, setEfectivoTxt] = useState("");
  const [caja, setCaja] = useState(""); // lo elegido para este cobro; "": la habitual
  const [cajaAhorro, setCajaAhorro] = useState("");
  const [cajasLeidas, setCajasLeidas] = useState<CajaCobro[] | null>(); // llegan con los datos del vehículo
  const cajas = useCajas(cajasLeidas);
  const cajaSel = cajaElegida(cajas, "ingresos", "BOB", caja);
  const cajaAhorroSel = cajaElegida(cajas, "ahorro", "BOB", cajaAhorro);
  const [fase, setFase] = useState<Fase>("edicion");
  const [falla, setFalla] = useState<Falla | null>(null);
  const [errEfectivo, setErrEfectivo] = useState("");
  const [hecho, setHecho] = useState<{ cobro: Cobro; efectivo: number; modo: Modo } | null>(null);
  const [recientes, setRecientes] = useState<Reciente[] | null>(null);
  const [verificado, setVerificado] = useState(false); // en «pendiente»: ya se recargaron semanas y últimos cobros
  const [paraImprimir, setParaImprimir] = useState<{ recibos: ReciboImpreso[]; hoja: boolean } | null>(null);
  const [imprimiendo, setImprimiendo] = useState<Papel | null>(null);
  const [conHoja, setConHoja] = useState(true); // el interruptor de Configuración: se relee con los últimos cobros
  const [errImp, setErrImp] = useState("");
  const [anular, setAnular] = useState<string | null>(null); // grupo del cobro que se anula
  const clave = useRef<string | null>(null); // una por cobro pretendido: se conserva en los reintentos y se renueva si cambia lo cobrado
  const envio = useRef<EnvioCobro | null>(null); // el mismo valor que `enviado`, para leerlo sin esperar al render
  const sinRespuesta = useRef(false); // esta clave ya tuvo un envío sin respuesta: un rechazo posterior no prueba que no se registró
  const enVuelo = useRef(false);
  const cargado = useRef(false); // ya se leyó el vehículo una vez: al volver a mostrar la pantalla se relee sin tocar la selección
  const efectivoRef = useRef<HTMLInputElement>(null);
  const nuevoRef = useRef<HTMLButtonElement>(null);
  const rejilla = useRef<HTMLDivElement>(null);
  const meses = useRef<HTMLFieldSetElement>(null); // solo camioneta
  const seq = useRef(0);
  const alNuevoRef = useRef(alNuevo);

  const vista = vistaCobro(datos, nivelando);
  const aviso = vista.aviso;
  const congelado = fase === "enviando" || fase === "pendiente"; // con un envío en curso o sin respuesta, manda lo enviado, no lo que se relea
  const modo = congelado && enviado ? enviado.modo : vista.modo;
  const debeAnual = datos ? anualElegida(datos, nivelando) : null; // volqueta: la gestión que se cobra
  const precio = modo === "nivelacion" ? (aviso?.tipo === "falta" ? aviso.precio : null) : modo === "frecuencia_anual" ? (debeAnual?.precio ?? null) : (datos?.precio ?? null);
  const base = !!vehiculo && !baja && carga === "ok" && modo !== null && precio !== null;
  const puedeCobrar = base && fase === "edicion"; // las entradas solo se tocan en edición
  const bloqueado = fase === "enviando" || fase === "pendiente";
  useFijarPapel(bloqueado);
  const semanas = datos?.semanas ?? [];
  const rejillaActiva = puedeCobrar && vista.semanasActivas;
  const limite = vista.limite; // las semanas de una gestión posterior están bloqueadas

  // Selección que corresponde a lo que acaba de leerse: la semana actual si se puede cobrar.
  function seleccionDe(d: DatosCobro) {
    const v = vistaCobro(d, false);
    // La camioneta paga por mes: no se le marca una semana sola de antemano.
    setSel(d.cobra === "frecuencia_camioneta" ? new Set() : seleccionInicial(d.semanas, v.semanasActivas && !d.baja, v.limite));
  }

  // "pendiente": solo refresca los datos; no toca la selección (ni la clave) ni muestra errores. Devuelve si se pudo leer.
  // Con un envío en vuelo o sin respuesta, toda relectura es «pendiente» (también la que empezó antes y termina durante el envío):
  // lo enviado manda, y recortar la selección o cambiar la carga haría que «Reintentar» no reenvíe lo mismo.
  async function cargarDatos(pedido: "inicial" | "despues" | "pendiente"): Promise<boolean> {
    if (!vehiculo) return false;
    const congelada = () => enVuelo.current || sinRespuesta.current;
    let modoCarga = congelada() ? "pendiente" : pedido;
    const mia = ++seq.current;
    let r;
    try {
      r = await cobroDeVehiculo(vehiculo, papel);
    } catch {
      if (mia === seq.current && modoCarga !== "pendiente" && !congelada()) setCarga("servicio");
      return false;
    }
    if (mia !== seq.current) return false;
    if (congelada()) modoCarga = "pendiente";
    if (!r.ok) {
      if (modoCarga !== "pendiente") setCarga(r.motivo);
      return false;
    }
    setDatos(r.datos);
    alSuyos({ de: vehiculo, suyos: r.datos.suyos });
    setCajasLeidas(r.cajas);
    if (modoCarga === "pendiente") return true;
    setCarga("ok");
    if (modoCarga === "inicial") { cargado.current = true; seleccionDe(r.datos); }
    else {
      // Tras un cobro o un rechazo: lo que ya quedó pagado sale de la selección.
      const libres = new Set(r.datos.semanas.filter((s) => seleccionable(s, true, vistaCobro(r.datos, false).limite)).map((s) => s.lunes));
      setSel((a) => {
        const n = new Set([...a].filter((l) => libres.has(l)));
        if (n.size !== a.size) clave.current = null;
        return n;
      });
    }
    return true;
  }

  // Pide los datos al servidor (queda registrado: lo repetido sale como COPIA), pinta el DOM de impresión y abre el diálogo del navegador.
  // El recibo sale siempre en rollo, también en un puesto que eligió carta para otras pantallas; la hoja de ruta, en su formulario oficio: dos impresiones.
  async function imprimir(destino: Parameters<typeof imprimirRecibos>[0], papel: Papel) {
    if (imprimiendo) return;
    setImprimiendo(papel);
    setErrImp("");
    try {
      const hoja = papel === "hoja";
      const r = await imprimirRecibos(destino, hoja);
      if (!r.ok) {
        setErrImp(r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : r.motivo === "negocio" ? (r.mensaje ?? "No se pudo imprimir.") : "No se pudo preparar la impresión. Vuelve a intentarlo.");
        return;
      }
      // Decisión: se registra en el servidor antes de abrir el diálogo; si la cajera cancela, la siguiente impresión sale como COPIA.
      try {
        flushSync(() => setParaImprimir({ hoja, recibos: r.recibos }));
        window.addEventListener("afterprint", () => setParaImprimir(null), { once: true });
        await imprimirComo("documento");
      } catch {
        setParaImprimir(null);
        setErrImp("No se pudo abrir la impresión. Revisa la impresora y vuelve a intentarlo.");
      }
    } catch {
      setErrImp("No hay conexión con el servidor. Revisa la red y vuelve a intentarlo.");
    } finally {
      setImprimiendo(null);
    }
  }

  async function cargarRecientes(): Promise<boolean> {
    try {
      const r = await ultimosCobros();
      if (r.ok) { setRecientes(r.filas); setConHoja(r.conHoja); }
      return r.ok;
    } catch {
      return false; // la tabla es informativa: si falla, queda lo que había
    }
  }

  // Relee el vehículo y los últimos cobros: hasta tener los dos no se puede descartar.
  function revisar() {
    void Promise.all([cargarDatos("pendiente"), cargarRecientes()]).then((r) => setVerificado(r.every(Boolean)));
  }

  useEffect(() => {
    // Se monta una vez por vehículo (el padre usa key): la carga inicial no depende de nada más. Los setState ocurren tras un await.
    // Con Activity el efecto vuelve a correr al regresar a la pantalla: lo ya elegido no se pierde.
    // Con un cobro sin respuesta se repite la revisión: esta lectura anula la que quedó a medias y sin ella «Descartar» no se habilitaría.
    if (sinRespuesta.current && !enVuelo.current) revisar();
    else {
      void cargarDatos(cargado.current ? "despues" : "inicial");
      void cargarRecientes();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    alNuevoRef.current = alNuevo;
  });

  // El buscador no puede cambiar de vehículo mientras hay un cobro en vuelo o por confirmar: la respuesta se perdería.
  useEffect(() => {
    alOcupado(bloqueado);
    // Sin limpieza: al ocultarse la pantalla (Activity) el cobro sigue por confirmar y el buscador no debe creer que quedó libre.
  }, [bloqueado, alOcupado]);

  useEffect(() => { alEscrito(fase === "edicion" && (tocado.current || efectivoTxt.trim() !== "")); });

  useEffect(() => {
    if (fase !== "enviando" && fase !== "pendiente") return;
    const f = (e: BeforeUnloadEvent) => { e.preventDefault(); e.returnValue = ""; };
    window.addEventListener("beforeunload", f);
    return () => window.removeEventListener("beforeunload", f);
  }, [fase]);

  // Tras cobrar: el foco va a «Nuevo cobro»; Esc o F2 también empiezan uno nuevo.
  useEffect(() => {
    if (fase !== "hecho") return;
    nuevoRef.current?.focus();
    const t0 = performance.now();
    const f = (e: KeyboardEvent) => {
      if (document.querySelector("dialog[open]")) return; // con un diálogo abierto (anular), Esc lo cierra a él y no empieza otro cobro
      if (e.key === "Escape" || e.key === "F2") { e.preventDefault(); alNuevoRef.current(); }
      // Un Enter sostenido (o doble) del cobro no debe activar «Nuevo cobro» y borrar la confirmación.
      else if (e.key === "Enter" && (e.repeat || performance.now() - t0 < 400)) { e.preventDefault(); e.stopPropagation(); }
    };
    document.addEventListener("keydown", f, true);
    return () => document.removeEventListener("keydown", f, true);
  }, [fase]);

  // F3 semanas, F4 efectivo.
  useEffect(() => {
    const f = (e: KeyboardEvent) => {
      if (e.key === "F3") { e.preventDefault(); (meses.current?.querySelector<HTMLElement>("input:not(:disabled)") ?? rejilla.current?.querySelector<HTMLElement>("button[tabindex='0']"))?.focus(); }
      else if (e.key === "F4") { e.preventDefault(); efectivoRef.current?.focus(); efectivoRef.current?.select(); }
    };
    document.addEventListener("keydown", f);
    return () => document.removeEventListener("keydown", f);
  }, []);

  // Lo marcado no depende de la fase: con un envío en curso o sin respuesta manda lo enviado, como en el panel.
  const marcadas = congelado && enviado && "lunes" in enviado ? new Set(enviado.lunes) : conExigidas(sel, semanas, base && vista.semanasActivas, limite);
  const lunesSel = semanas.filter((s) => marcadas.has(s.lunes)).map((s) => s.lunes);
  const ahorroCerrado = datos?.ahorroCerrado ?? false; // fuera de plazo no se ofrece: lo escrito antes de saberlo tampoco cuenta
  const ofreceAhorro = modo === "hoja" && conAhorro && !ahorroCerrado; // solo con hojas y con el campo a la vista
  const titularAhorro = datos?.habitual ?? null;
  // Con semanas atrasadas el ahorro va en dos campos: el nivelado (el de esas semanas) y el de la actual, con las adelantadas. Se registran aparte.
  const enviadoHoja = congelado && enviado?.modo === "hoja" ? enviado : null;
  const lunesCobro = enviadoHoja?.lunes ?? lunesSel;
  const lunesAtr = modo !== "hoja" ? [] : enviadoHoja ? enviadoHoja.lunes.slice(0, enviadoHoja.atraso?.n ?? 0)
    : semanas.filter((s) => s.atrasada && marcadas.has(s.lunes)).map((s) => s.lunes);
  const lunesAct = lunesCobro.filter((l) => !lunesAtr.includes(l));
  const ofreceNivelado = ofreceAhorro && lunesAtr.length > 0;
  const ofreceActual = ofreceAhorro && (lunesAtr.length === 0 || lunesAct.length > 0);
  const campo = (ofrece: boolean, manual: string | null, lunes: string[], mandado: number | null | undefined) =>
    enviadoHoja ? (mandado ? textoAhorro(Math.round(mandado * 100)) : "")
      : campoAhorro(ofrece, manual, habitualPropuesto(titularAhorro), titularAhorro ? semanasDeAhorro(lunes, titularAhorro) : 0);
  // Guardar el habitual no recalcula lo que se ve mientras no cambien las semanas. No cuenta como escrito a mano para decidir cuál guardar.
  const quieto = fijo?.de === lunesCobro.join() ? fijo : null;
  const actualDado = ahorroManual ?? quieto?.actual ?? null, nivDado = nivManual ?? quieto?.niv ?? null;
  const ahorroCampo = campo(ofreceActual, actualDado, lunesAct, enviadoHoja?.ahorro);
  const nivCampo = campo(ofreceNivelado, nivDado, lunesAtr, enviadoHoja?.ahorroNivelado);
  const monto = (t: string) => (t.trim() === "" ? 0 : parsearMonto(t));
  const ahorroMonto = monto(ahorroCampo);
  const nivMonto = monto(nivCampo);
  const ahorroValido = (ahorroMonto !== null && nivMonto !== null) || modo !== "hoja";
  const ahorro = modo === "hoja" ? (ahorroMonto ?? 0) : 0;
  const nivelado = modo === "hoja" ? (nivMonto ?? 0) : 0;
  // Lo que quedaría como habitual al guardar lo escrito; null si no hay nada distinto que guardar.
  const [habMonto, habLunes] = habitualDeAtrasadas(ahorro, nivelado, ahorroManual, nivManual) ? [nivelado, lunesAtr] : [ahorro, lunesAct];
  const nuevoHabitual = ofreceAhorro && titularAhorro && habMonto > 0 ? porSemana(habMonto, semanasDeAhorro(habLunes, titularAhorro) || habLunes.length) : null;
  // Las exigidas a quien vuelve: en el detalle van en una sola línea (pueden ser 51).
  const fijas = semanas.filter((s) => s.exigida && marcadas.has(s.lunes));
  const retorno = datos ? fraseRetorno(semanas, datos.cobra === "hoja" ? "hojas" : "semanas", !rejillaActiva) : null;
  // Cuántas cosas se cobran: semanas elegidas o la nivelación de la gestión entera. El importe de la nivelación lo da el servidor.
  const unidades = modo === "nivelacion" ? (aviso?.tipo === "falta" && aviso.total ? 1 : 0) : modo === "frecuencia_anual" ? (precio ? 1 : 0) : lunesSel.length;
  // Hoja de ruta: las semanas ya transcurridas no llevan hoja y valen la tarifa de nivelación.
  const nAtr = modo === "hoja" ? semanas.filter((s) => s.atrasada && marcadas.has(s.lunes)).length : 0;
  // Otro precio vale para todo lo que se cobra ahora y solo para eso: si al releer cambia el modo o la gestión, lo escrito ya no cuenta.
  const precioDe = `${modo}:${modo === "nivelacion" ? aviso?.gestion : modo === "frecuencia_anual" ? debeAnual?.gestion : ""}`;
  const precioTexto = precioEscrito?.de === precioDe ? precioEscrito.texto : null;
  const precioAtr = nAtr > 0 ? (datos?.atrasadas?.precio ?? null) : null;
  // Las frecuencias de gestiones pasadas cobran cada una su precio.
  const deFrecuencia = modo === "frecuencia_semanal" ? semanas.filter((s) => marcadas.has(s.lunes)) : [];
  const preciosFrec = [...new Set(deFrecuencia.map((s) => s.precio ?? precio))];
  const precioNormal = preciosFrec.length === 1 ? preciosFrec[0] : nAtr > 0 && nAtr === lunesSel.length ? (precioAtr ?? precio) : precio;
  const dosPrecios = (precioAtr !== null && precioAtr !== precioNormal) || preciosFrec.length > 1;
  const precioCent = parsearMonto(precioTexto ?? "");
  const precioValido = !precioTexto?.trim() || (precioCent !== null && precioCent >= 10 && precioCent < 100_000_000);
  const otroPrecio = precioValido && precioCent !== null && (precioCent !== precioNormal || dosPrecios) ? precioCent : null;
  const precioCobro = otroPrecio ?? precio;
  const atraso = nAtr > 0 ? { n: nAtr, precio: otroPrecio ?? precioAtr ?? 0 } : undefined;
  const sinAtrasadas = atraso ? (datos?.atrasadas?.motivo ?? null) : null;
  const total = modo === "nivelacion" ? (aviso?.tipo === "falta" ? (otroPrecio !== null ? otroPrecio * aviso.faltante : (aviso.total ?? 0)) : 0) : modo === "frecuencia_anual" ? (precioCobro ?? 0)
    : modo === "frecuencia_semanal" ? deFrecuencia.reduce((a, s) => a + (otroPrecio ?? s.precio ?? precio ?? 0), 0) : totalCobro(lunesSel.length - nAtr, precioCobro ?? 0, ahorro) + nAtr * (atraso?.precio ?? 0) + nivelado;
  const efectivo = parsearMonto(efectivoTxt);
  const hayEfectivo = efectivoTxt.trim() !== "";

  // Lo que se enviaría ahora, o null si no hay nada que cobrar.
  function calculado(): EnvioCobro | null {
    if (!base || unidades === 0 || sinAtrasadas) return null;
    const otro = { ...(otroPrecio !== null && { precio: aBs(otroPrecio) }), ...(cajaSel && { caja: cajaSel }) };
    if (modo === "hoja") return { ...otro, modo, lunes: lunesSel, ahorro: ahorro > 0 ? aBs(ahorro) : null, ...(nivelado > 0 && { ahorroNivelado: aBs(nivelado) }), total: aBs(total), atraso,
      ...(ahorro + nivelado > 0 && cajaAhorroSel && { cajaAhorro: cajaAhorroSel }) };
    if (modo === "frecuencia_semanal") return { ...otro, modo, lunes: lunesSel, total: aBs(total), ...(deDerecho && { derecho: true }) };
    if (modo === "frecuencia_anual" && debeAnual) return { ...otro, modo, gestion: debeAnual.gestion, total: aBs(total) };
    if (modo === "nivelacion" && aviso?.tipo === "falta") return { ...otro, modo, gestion: aviso.gestion, total: aBs(total), cantidad: aviso.faltante, unidad: aviso.unidad };
    return null;
  }

  function cambioDeCobro() {
    tocado.current = true;
    clave.current = null;
    envio.current = null;
    sinRespuesta.current = false;
    setFalla(null);
  }

  function tocar(s: Semana) {
    if (!seleccionable(s, rejillaActiva, limite)) return;
    cambioDeCobro();
    setSel((a) => alternar(a, s, rejillaActiva, limite, semanas));
  }

  // Camioneta: paga por mes. La casilla marca o quita el suyo y M, el siguiente con algo por pagar.
  const porMes = datos?.cobra === "frecuencia_camioneta";
  const mesesVista = porMes ? porMeses(semanas, !!vehiculo && !baja, limite) : [];
  const mesSiguiente = rejillaActiva ? siguienteMes(mesesVista, marcadas) : undefined;
  function tocarMes(m: Mes) {
    cambioDeCobro();
    setSel((a) => alternarMes(a, m, marcadas, semanas, limite));
  }

  function enRejilla(e: React.KeyboardEvent) {
    const btns = [...(rejilla.current?.querySelectorAll<HTMLButtonElement>("button") ?? [])];
    const i = btns.indexOf(document.activeElement as HTMLButtonElement);
    if (e.key === "p" || e.key === "P") {
      e.preventDefault();
      if (!rejillaActiva) return;
      cambioDeCobro();
      setSel((a) => marcarPendientes(a, semanas, rejillaActiva, limite));
      return;
    }
    if ((e.key === "m" || e.key === "M") && mesSiguiente) {
      e.preventDefault();
      tocarMes(mesSiguiente);
      return;
    }
    if (i < 0 || !btns.length) return;
    const lado = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
    const alto = { ArrowUp: -1, ArrowDown: 1 }[e.key];
    if (lado === undefined && alto === undefined) return;
    e.preventDefault();
    // Arriba y abajo van por posición y no por índice (con gestiones atrasadas hay filas incompletas): la fila más cercana y, en ella, la columna más cercana.
    const yo = btns[i];
    const lejos = (b: HTMLButtonElement) => Math.abs(b.offsetTop - yo.offsetTop) * 10_000 + Math.abs(b.offsetLeft - yo.offsetLeft);
    const j = lado !== undefined ? i + lado : btns.indexOf(btns.filter((b) => (b.offsetTop - yo.offsetTop) * alto! > 0).sort((a, b) => lejos(a) - lejos(b))[0]);
    if (j >= 0 && j < btns.length) {
      btns.forEach((b, k) => (b.tabIndex = k === j ? 0 : -1));
      btns[j].focus();
    }
  }

  async function cobrar() {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    // En edición se envía lo calculado con lo que se ve; en un reintento, exactamente lo guardado en el primer envío (el precio, la selección
    // o el vehículo releído pudieron cambiar) y el efectivo se valida solo contra ese total.
    const reintento = fase === "pendiente";
    if (!reintento && base && !precioValido) {
      setFalla({ texto: "El precio debe ser un monto como 54, 54,50 o 1.234,00." });
      return precioRef.current?.focus();
    }
    const plan = cobroAEnviar(fase, envio.current, reintento ? null : calculado());
    if (!plan) {
      if (fase === "edicion" && rejillaActiva && unidades === 0) setFalla({ texto: porMes ? "Elige los meses que paga." : "Elige las semanas que paga." });
      return;
    }
    const intento = intentoCobro({ efectivoTexto: efectivoTxt, efectivo, total: plan.totalCent, nSemanas: 1, ahorroValido: reintento || ahorroValido, puedeCobrar: reintento || base });
    setErrEfectivo("");
    if (intento === "nada") return;
    if (intento === "ahorro_invalido") return setFalla({ texto: "El ahorro debe ser un monto como 10, 10,50 o 1.234,00." });
    if (intento !== "cobrar") {
      setErrEfectivo(
        intento === "pedir_efectivo" ? "Escribe el efectivo recibido para cobrar."
        : intento === "efectivo_invalido" ? "El efectivo debe ser un monto como 200, 200,50 o 1.234,00."
        : `Efectivo insuficiente. Faltan ${formatearBs(plan.totalCent - (efectivo ?? 0))}.`,
      );
      efectivoRef.current?.focus();
      efectivoRef.current?.select();
      return;
    }
    const e = plan.envio;
    enVuelo.current = true;
    setVerificado(false);
    setFase("enviando");
    setFalla(null);
    clave.current ??= crypto.randomUUID();
    envio.current = e;
    setEnviado(e);
    let r;
    try {
      r = await enviarCobro(clave.current, vehiculo!, e, papel);
    } catch {
      enVuelo.current = false;
      return pendiente("No hay respuesta del servidor.");
    }
    enVuelo.current = false;
    if (r.ok) {
      sinRespuesta.current = false; // ya se sabe el resultado: lo que se relea desde aquí es normal
      setHecho({ cobro: r.cobro, efectivo: efectivo!, modo: e.modo });
      setFase("hecho");
      void cargarDatos("despues");
      void cargarRecientes();
      return;
    }
    // «servicio» puede ser un corte entre el servidor web y la base después de confirmar: tampoco sabemos si se registró.
    if (r.motivo === "servicio") return pendiente("El servicio no respondió.");
    const texto =
      r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso."
      : r.motivo === "permiso" ? "No tienes permiso para cobrar."
      : r.motivo === "entrada" ? "No se pudo cobrar: los datos del cobro no son válidos. Recarga la página."
      : (r.mensaje ?? "No se pudo cobrar.");
    // Un rechazo no prueba que un envío anterior sin respuesta no se registró: se conserva la clave y se revisa antes de seguir.
    if (sinRespuesta.current) {
      setFase("pendiente");
      setFalla({ texto: `${texto} El cobro anterior puede haberse registrado.`, sesion: r.motivo === "sesion" });
      setVerificado(false);
      revisar();
      return;
    }
    envio.current = null;
    setEnviado(null);
    setFase("edicion");
    setFalla({ texto, sesion: r.motivo === "sesion" });
    if (r.motivo === "negocio") void cargarDatos("despues"); // otro puesto pudo cobrar lo mismo
  }

  // Sin respuesta no sabemos si se registró: se conserva la clave (Reintentar devuelve los mismos recibos) y se bloquea todo hasta revisar.
  function pendiente(texto: string) {
    sinRespuesta.current = true;
    setFase("pendiente");
    setFalla({ texto: `${texto} El cobro puede haberse registrado.` });
    setVerificado(false);
    revisar();
  }

  // Lo recién cobrado puede ser lo que se anuló: el panel deja de decir «Cobro registrado».
  function alAnular(ids: string[]) {
    setHecho((h) => h && { ...h, cobro: { ...h.cobro, recibos: marcarAnulados(h.cobro.recibos, ids) } });
    void Promise.all([cargarRecientes(), cargarDatos("despues")]); // con un envío en vuelo o sin respuesta, cargarDatos lo trata como «pendiente»
  }

  function descartar() {
    cambioDeCobro(); // las semanas, el ahorro y la caja siguen puestos: al cambiar de vehículo se pregunta
    setEnviado(null);
    setEfectivoTxt(""); // el efectivo puesto era del cobro descartado
    setPrecioEscrito(null);
    setErrEfectivo("");
    setNivelando(false);
    setFase("edicion");
    void cargarDatos("despues"); // si sí se registró, lo cobrado sale de la selección
  }

  // Tras cobrar la nivelación: se recarga el vehículo y el panel vuelve a las semanas (o a la siguiente gestión por nivelar).
  function seguirConSemanas() {
    cambioDeCobro();
    tocado.current = false;
    setEnviado(null);
    setHecho(null);
    setNivelando(false);
    setCaja("");
    setCajaAhorro("");
    setAhorroManual(null);
    setNivManual(null);
    setFijo(null);
    setPrecioEscrito(null);
    setAvisoHabitual({});
    setEfectivoTxt("");
    setErrEfectivo("");
    setErrImp("");
    setFase("edicion");
    setCarga("cargando");
    void cargarDatos("inicial");
  }

  // Acción aparte del cobro: no lo registra ni cambia lo que se va a cobrar. porSem null: quitarlo.
  async function cambiarHabitual(porSem: number | null) {
    const persona = datos?.habitual?.persona, vehiculo = elegida?.vehiculo_id;
    if (!persona || !vehiculo || guardandoHabitual) return;
    setGuardandoHabitual(true);
    setAvisoHabitual({});
    setFijo({ de: lunesCobro.join(), actual: ahorroCampo, niv: nivCampo }); // antes de cambiar el habitual: el total no se mueve
    const f = new FormData();
    f.set("persona", persona);
    f.set("vehiculo", vehiculo);
    if (porSem === null) f.set("quitar", "si");
    else f.set("importe", textoAhorro(porSem));
    try {
      const r = await guardarHabitual(f);
      setAvisoHabitual({ ...r, quitado: porSem === null && !!r.ok });
      if (r.ok) {
        // Solo cambia el habitual: lo que se ve sigue siendo lo que se cobra ahora. El foco no se pierde con el botón que desaparece,
        // ni se le quita a quien ya pasó a otro campo.
        const foco = document.activeElement;
        if (foco === document.body || foco === guardarHabitualRef.current || foco === quitarHabitualRef.current) ahorroRef.current?.focus();
        setDatos((d) => d?.habitual ? { ...d, habitual: { ...d.habitual, importe: porSem } } : d); // lo que se ve no cambia (quieto)
      }
    } catch (e) {
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar
      setAvisoHabitual({ error: `No hay conexión con el servidor. No se sabe si el ahorro habitual quedó ${porSem === null ? "quitado" : "guardado"}.` });
    } finally {
      setGuardandoHabitual(false);
    }
  }

  function alTeclearPanel(e: React.KeyboardEvent) {
    if (e.key === "Enter" && (e.target === efectivoRef.current || e.ctrlKey)) {
      e.preventDefault();
      if (!e.repeat) void cobrar();
    }
  }

  const motivoNo =
    !elegida ? ""
    : !vehiculo ? "Esta persona no tiene vehículo: no hay nada que cobrar."
    : baja ? "No se le puede cobrar: vehículo dado de baja."
    : datos && carga === "ok" ? (motivoSinCobro(datos) ?? "")
    : "";
  // El motivo se muestra solo donde están las semanas (una región de alerta), no también en el panel.

  const gestion = gestionBase(semanas);
  const conPasadas = semanas.some((s) => s.precio !== undefined);
  const celdas: (Semana | number)[] = [...semanas];
  const ult = semanas[semanas.length - 1];
  if (ult && ult.gestion === gestion) for (let n = ult.semana + 1; n <= 52; n++) celdas.push(n);
  const primerTab = Math.max(0, semanas.some((s) => s.debe && !s.optativa) ? semanas.findIndex((s) => s.debe && !s.optativa) : semanas.findIndex((s) => s.actual));

  const deHojas = datos?.cobra === "hoja";
  const deDerecho = datos?.cobra === "derecho_trabajo";
  const anual = datos?.cobra === "frecuencia_anual";
  const unidad = modo === "nivelacion" ? "Nivelación por cobrar" : anual ? (debeAnual ? "" : "Al día") : !vista.semanasActivas ? "" : lunesSel.length === 0 ? "Ninguna elegida" : `${lunesSel.length} ${lunesSel.length === 1 ? "elegida" : "elegidas"}`;
  const mostrar = congelado && enviado ? enviado : null; // lo enviado manda en el panel mientras se espera la respuesta
  const totalPanel = mostrar ? Math.round(mostrar.total * 100) : total;
  const faltan = hayEfectivo && efectivo !== null ? totalPanel - efectivo : 0;
  const conEfectivo = hayEfectivo && efectivo !== null && (mostrar !== null || (unidades > 0 && !sinAtrasadas));
  const ahorroPanel = mostrar ? (mostrar.modo === "hoja" && mostrar.ahorro ? Math.round(mostrar.ahorro * 100) : 0) : ahorro;
  const nivPanel = mostrar ? (mostrar.modo === "hoja" && mostrar.ahorroNivelado ? Math.round(mostrar.ahorroNivelado * 100) : 0) : nivelado;
  const deSemanas = (ls: string[]) => {
    const ss = semanas.filter((s) => ls.includes(s.lunes));
    return ss.length === ls.length && ss.length ? `${ss.length === 1 ? "Semana" : "Semanas"} ${listaSemanas(ss, gestion)}. ` : ""; // tras releer puede faltar alguna
  };
  const nombre = deDerecho ? "Derecho al trabajo" : datos?.cobra === "frecuencia_semanal" ? "Frecuencia semanal" : datos?.cobra === "frecuencia_camioneta" ? "Frecuencia de camionetas" : "Semanas";
  const titulo = anual ? "Frecuencia anual" : gestion ? `${nombre} de ${gestion}` : nombre;

  function cobrarNivelacion() {
    setNivelando(true);
    setTimeout(() => { efectivoRef.current?.focus(); efectivoRef.current?.scrollIntoView({ block: "center" }); }, 50);
  }

  return (
    <>
      <div className="s-weeks">
        <div className="sec-head">
          <h2 className="sec" id="weeks-h">{titulo}</h2>
          <p className="hint" aria-live="polite">{vehiculo && carga === "ok" && !motivoNo ? unidad : ""}</p>
        </div>
        {fase === "edicion" && aviso && <AvisoNivelacion aviso={aviso} vehiculo={vehiculo!} rol={rol} nivelando={nivelando} hayVendibles={vista.hayVendibles} alCobrar={cobrarNivelacion} alVolver={() => { cambioDeCobro(); setNivelando(false); }} />}
        {fase === "edicion" && carga === "ok" && !motivoNo && datos?.derecho && (
          <div className="niv" role="status"><Icono nombre="circle-alert" /><div>
            <b>{deDerecho ? "Se cobra derecho al trabajo, no hoja de ruta." : "Este vehículo tiene derecho al trabajo."}</b>
            <span>{datos.derecho.desde && `Rige desde el ${formatearFecha(datos.derecho.desde)}.`}{datos.derecho.primero && ` Antes: ${datos.derecho.primero}.`}</span>
          </div></div>
        )}
        {fase === "edicion" && carga === "ok" && datos?.canaston && (
          <div className="niv" role="status"><Icono nombre="triangle-alert" /><div>
            <b>Canastón {datos.canaston.gestion}: {datos.canaston.faltan === 1 ? "le falta" : "le faltan"} {cuantas(datos.canaston.faltan, datos.cobra === "hoja" ? "hojas" : "semanas")}.</b>
            <span>Pagó {datos.canaston.pagadas} de {datos.canaston.minimo}. El plazo termina el {formatearFecha(datos.canaston.limite)}: {faltanDias(datos.canaston.dias)}.</span>
          </div></div>
        )}
        {fase === "edicion" && carga === "ok" && !motivoNo && datos?.bloqueo && (
          <div className="niv" role="alert">
            <Icono nombre="circle-alert" />
            <div><b>Bloqueado: {datos.bloqueo}</b><span>{anual ? "No se le cobra la gestión en curso; las anteriores" : `No se le ${datos.cobra === "hoja" ? "venden hojas" : "cobran semanas"} desde la semana actual; lo atrasado`} y sus deudas sí. Contabilidad lo desbloquea en Socios.</span></div>
            {rol === "CON" && <Link className="btn" href={`/socios/vehiculo/${vehiculo}#bloqueo`}>Ver el bloqueo</Link>}
          </div>
        )}
        {fase === "edicion" && carga === "ok" && !motivoNo && retorno && (
          <div className="niv" role="status"><Icono nombre="triangle-alert" /><div><span>{retorno}</span></div></div>
        )}
        {fase === "edicion" && carga === "ok" && !motivoNo && sinAtrasadas && (
          <div className="niv" role="alert"><Icono nombre="circle-alert" /><div><span>Las semanas ya transcurridas no se pueden cobrar: {sinAtrasadas}. Avisa a Contabilidad.</span></div></div>
        )}
        {fase === "edicion" && carga === "ok" && !motivoNo && datos?.autorizacion && (
          <div className="niv" role="status">
            <Icono nombre="circle-alert" />
            <div><b>Autorizado a seguir comprando sin pagar las gestiones anteriores.</b><span>{datos.autorizacion.motivo}</span></div>
            {anual && datos.anual!.debidas[0] && datos.anual!.debidas[0].gestion < datos.autorizacion.gestion && (
              <button type="button" className="btn" onClick={() => { cambioDeCobro(); setNivelando((n) => !n); }}>
                {nivelando ? `Volver a ${datos.autorizacion.gestion}` : `Cobrar la gestión ${datos.anual!.debidas[0].gestion}`}
              </button>
            )}
          </div>
        )}
        {papel && datos?.titular && datos.titular !== elegida?.nombre && (
          <div className="niv" role="status"><Icono nombre="circle-alert" /><div><span>En la fecha del recibo el titular era <b>{datos.titular}</b>: el recibo sale a su nombre.</span></div></div>
        )}
        {carga === "ok" && datos?.anterior && (datos.anterior.estado === "al_dia" || datos.anterior.estado === "exento"
          ? <p className="hint">{textoAnterior(datos.anterior, datos.cobra)}.</p>
          : <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>{textoAnterior(datos.anterior, datos.cobra)}.</span></p>)}
        {carga === "ok" && !motivoNo && datos && !anual && gestion && <Cuenta datos={datos} gestion={gestion} />}
        <div className="weeks-box" aria-busy={carga === "cargando"}>
          {!vehiculo || carga !== "ok" || motivoNo ? (
            <div className="weeks-empty" role={carga === "servicio" || carga === "sesion" || carga === "permiso" || motivoNo ? "alert" : "status"}>
              {carga === "cargando" ? <><Icono nombre="loader-circle" className="spin" />Cargando…</>
                : carga === "servicio" ? <span>No se pudo cargar el vehículo. <button type="button" className="enlace" onClick={() => { setCarga("cargando"); void cargarDatos("inicial"); }}>Reintentar</button></span>
                : carga === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso."
                : carga === "permiso" ? "No tienes permiso para cobrar."
                : motivoNo || "Las semanas aparecen al elegir un vehículo."}
            </div>
          ) : anual ? (
            <Gestiones anual={datos!.anual!} elegida={debeAnual && otroPrecio !== null && modo === "frecuencia_anual" ? { ...debeAnual, precio: otroPrecio } : debeAnual} />
          ) : (
            <>
              {porMes && <MesesCamioneta ref={meses} meses={mesesVista} marcadas={marcadas} precioDe={(s) => otroPrecio ?? s.precio ?? precio ?? 0} activas={rejillaActiva} alMarcar={tocarMes} onKeyDown={enRejilla} />}
              <Sueltas plegada={porMes}>
                <div className={`weeks-grid${vista.semanasActivas ? "" : " en-pausa"}`} id="semanas" ref={rejilla} role="group" aria-labelledby="weeks-h" onKeyDown={enRejilla}>
                  {celdas.map((c, i) => {
                    if (typeof c === "number") return <button key={`f${c}`} type="button" className="wk future" aria-disabled="true" tabIndex={-1} aria-label={`Semana ${c}, todavía no se puede cobrar`}>{c}</button>;
                    const pagada = estaPagada(c);
                    const marcada = marcadas.has(c.lunes);
                    const fija = marcada && !!c.exigida;
                    const bloqueada = !pagada && limite !== null && c.gestion > limite;
                    const vetada = !pagada && !c.condonada && !!c.bloqueada; // socio bloqueado
                    const porque = vetada ? "bloqueada: el socio está bloqueado" : bloqueada ? motivoBloqueo(aviso) : "";
                    const clases = ["wk", pagada ? "paid" : c.condonada ? "cond" : "pend", marcada && "sel", c.actual && "cur", c.debe && "debe", c.adelantada && "adel", (fija || !seleccionable(c, rejillaActiva, limite)) && "off", (bloqueada || vetada) && "bloq", fija && "fija"].filter(Boolean).join(" ");
                    const antes = celdas[i - 1] as Semana | undefined;
                    return (
                      <Fragment key={c.lunes}>
                      {conPasadas && antes?.gestion !== c.gestion && <p className="wk-anio">{c.precio !== undefined ? `Atrasadas de ${c.gestion}` : `Gestión ${c.gestion}`}</p>}
                      <button type="button" className={clases} tabIndex={i === primerTab ? 0 : -1} disabled={bloqueado}
                        aria-pressed={pagada ? undefined : marcada} aria-disabled={fija || !seleccionable(c, rejillaActiva, limite) || undefined}
                        aria-label={`Semana ${c.semana}${c.gestion !== gestion ? ` de ${c.gestion}` : ""}${c.actual ? ", semana actual" : ""}${c.debe ? ", atrasada" : ""}${c.adelantada ? ", por adelantado" : ""}${c.previa ? `, ${PAGADA_ANTES}, recibo ${c.recibo}, ${formatearFecha(c.pagada_el!)}` : pagada ? `, pagada, recibo ${c.recibo}` : ""}${c.condonada ? ", condonada" : ""}${fija ? ", obligatoria" : ""}${porque ? `, ${porque}` : ""}`}
                        title={c.previa ? `${PAGADA_ANTES}: recibo ${c.recibo}, ${formatearFecha(c.pagada_el!)}` : pagada ? `Pagada: ${c.recibo}` : c.condonada ? "Condonada: no se cobra" : porque ? porque : fija ? "Obligatoria para volver: no se puede quitar" : undefined} onClick={() => tocar(c)}>
                        {pagada && <Icono nombre="check" />}{c.semana}
                      </button>
                      </Fragment>
                    );
                  })}
                </div>
                <div className="legend" aria-hidden="true">
                  <span><i className="l-paid" />Pagada</span><span><i />Pendiente</span><span><i className="l-sel" />Se cobra ahora</span>
                  <span><i className="l-cur" />Semana actual</span>
                  {fijas.length > 0 && <span><i className="l-fija" />Obligatoria</span>}
                  {semanas.some((s) => s.condonada) && <span><i className="l-cond" />Condonada</span>}
                  {semanas.some((s) => s.adelantada) && <span><i className="l-adel" />Por adelantado</span>}
                  {semanas.some((s) => s.debe) && <span><i className="l-debe" />Semana atrasada</span>}
                  <span className="hint">Flechas para moverse, <kbd>Espacio</kbd> marca, <kbd>P</kbd> marca las pendientes</span>
                </div>
              </Sueltas>
              {/* A la vista: la rejilla de camionetas está plegada y el título del botón no se ve sin ratón. */}
              {semanas.filter((s) => s.previa).map((s) => <p key={s.lunes} className="hint">Semana {s.semana} de {s.gestion}: {PAGADA_ANTES.toLowerCase()}, recibo {s.recibo} del {formatearFecha(s.pagada_el!)}.</p>)}
            </>
          )}
        </div>
      </div>

      <div className="s-recent">
        <div className="sec-head"><h2 id="ult-cobros" className="sec">Últimos cobros del turno</h2></div>
        {errImp && fase !== "hecho" && <p className="err" role="alert">{errImp}</p>}
        <div className="recent" tabIndex={0} role="region" aria-label="Últimos cobros del turno">
          <table className="tbl" aria-labelledby="ult-cobros">
            <thead><tr><th scope="col">Hora</th><th scope="col">Cliente</th><th scope="col" className="col-rec">Recibos</th><th scope="col" className="num">Total Bs</th><th scope="col">Reimprimir{puedeAnular && <span className="sr-only"> o anular</span>}</th></tr></thead>
            <tbody>
              {recientes === null ? <tr><td colSpan={5} className="vacio">Cargando…</td></tr>
                : recientes.length === 0 ? <tr><td colSpan={5} className="vacio">Todavía no cobraste nada hoy.</td></tr>
                : recientes.map((r) => (
                  <tr key={r.grupo} className={r.anulado ? "void" : undefined}>
                    <td className="mono">{hora(r.hora)}</td>
                    <td className="cut" title={r.titular ?? undefined}>{r.placa ? `${formatearPlaca(r.placa)} · ` : ""}{r.titular ?? "—"}
                      {r.anulado && <span className="tag-void">Anulado</span>}{r.parcial && <span className="tag-void">Anulado en parte</span>}</td>
                    <td className="col-rec mono cob-recibos">{r.recibos.map((x, i) => <Fragment key={x}>{i > 0 && ", "}<span className="nw">{x}</span></Fragment>)}</td>
                    <td className="num">{formatearMonto(Math.round(r.total * 100))}</td>
                    <td>{r.con_rollo && <button type="button" className="enlace" disabled={!!imprimiendo} aria-label={`Reimprimir recibo ${r.recibos.join(", ")}`} onClick={() => void imprimir({ grupo: r.grupo }, "recibo")}>Recibo</button>}
                      {conHoja && r.con_hoja && <> <button type="button" className="enlace" disabled={!!imprimiendo} aria-label={`Reimprimir hoja de ruta ${r.recibos.join(", ")}`} onClick={() => void imprimir({ grupo: r.grupo }, "hoja")}>Hoja</button></>}
                      {puedeAnular && !r.anulado && <> <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${r.recibos.join(", ")}`} onClick={() => setAnular(r.grupo)}>Anular</button></>}</td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
      </div>

      <aside className="s-panel panel" aria-label="Cobro" onKeyDown={alTeclearPanel}>
        {fase === "hecho" && hecho ? (
          <Confirmacion cobro={hecho.cobro} efectivo={hecho.efectivo} modo={hecho.modo} siguienteAnual={debeAnual?.estado === "falta" && debeAnual.precio !== null && !debeAnual.motivo ? debeAnual.gestion : null} nuevoRef={nuevoRef} alNuevo={alNuevo} alSeguir={seguirConSemanas} imprimiendo={imprimiendo} error={errImp} conHoja={conHoja}
            alImprimir={(papel) => void imprimir(papel === "hoja" ? { operaciones: hecho.cobro.recibos.map((x) => x.operacion_id) } : { grupo: hecho.cobro.grupo }, papel)} />
        ) : (
          <>
            <div className="panel-body">
              <dl className="lines" aria-label="Detalle del cobro">
                {mostrar ? lineasDeEnvio(mostrar, semanas).map((l) => <Linea key={l.t} t={l.t} v={formatearBs(l.v)} />) : (
                  <>
                    {modo === "nivelacion" && aviso?.tipo === "falta" && (
                      <Linea t={`${tituloNivelacion(aviso.gestion, gestion)} · ${cuantas(aviso.faltante, aviso.unidad)}${precioCobro !== null ? ` × ${formatearBs(precioCobro)}` : ""}`} v={formatearBs(total)} />
                    )}
                    {anual && (debeAnual && modo === "frecuencia_anual"
                      ? <Linea t={`Frecuencia anual ${debeAnual.gestion}`} v={formatearBs(total)} />
                      : <dd className="vacio">{debeAnual ? "Todavía no se puede cobrar." : "No debe ninguna gestión."}</dd>)}
                    {(modo === "hoja" || modo === "frecuencia_semanal") && (
                      <>
                        {lunesSel.length === 0 && <dd className="vacio">{vista.semanasActivas || !datos ? (porMes ? "Elige los meses que paga." : "Elige las semanas que paga.") : datos.bloqueo ? "Bloqueado: no hay nada atrasado que cobrar." : aviso?.bloquea ? "Todavía no se puede vender." : "No hay semanas por cobrar."}</dd>}
                        {(modo === "hoja" ? lineasDeHojas(lunesSel, semanas, precioCobro ?? 0, atraso) : lineasDeFrecuencias(lunesSel, semanas, total, otroPrecio, deDerecho ? "Derecho al trabajo" : undefined))
                          .map((l) => <Linea key={l.t} t={l.t} v={sinAtrasadas ? "—" : formatearBs(l.v)} />)}
                      </>
                    )}
                  </>
                )}
                {nivPanel > 0 && <Linea t="Ahorro nivelado" v={formatearBs(nivPanel)} />}
                {ahorroPanel > 0 && <Linea t={nivPanel > 0 ? "Ahorro, semana actual" : "Ahorro"} v={formatearBs(ahorroPanel)} />}
              </dl>
              {rol !== "VEN" && base && (
                <div className="field">
                  <label htmlFor="precio">{modo === "frecuencia_anual" ? "Precio de la gestión (Bs)" : modo === "hoja" || (modo === "nivelacion" && deHojas) ? "Precio por hoja (Bs)" : "Precio por semana (Bs)"}</label>
                  <input ref={precioRef} className="input num" id="precio" name="precio" inputMode="decimal" autoComplete="off" readOnly={bloqueado}
                    value={congelado && enviado?.precio !== undefined ? textoAhorro(aCentavos(enviado.precio)) : (precioTexto ?? textoAhorro(precioNormal!))}
                    aria-describedby="precio-h" aria-invalid={!precioValido || undefined}
                    onBlur={() => { if (otroPrecio === null && precioValido) setPrecioEscrito(null); }} // volvió al normal: que no pase a semanas de otra tarifa
                    onChange={(e) => { setPrecioEscrito({ de: precioDe, texto: e.target.value }); cambioDeCobro(); }} />
                  <p className={precioValido ? "hint" : "err"} id="precio-h">
                    {!precioValido ? "Escribe un monto como 54, 54,50 o 1.234,00."
                      : dosPrecios ? `${precioAtr !== null ? `Normal: ${formatearBs(precioNormal!)}, y ${formatearBs(precioAtr)} las semanas atrasadas.` : "Cada gestión se cobra a su precio."} ${otroPrecio !== null ? "El que escribiste vale para todas, solo en este cobro." : "Si escribes otro, vale para todas."}`
                      : otroPrecio !== null ? `El precio normal es ${formatearBs(precioNormal!)}. El cambio vale solo para este cobro y queda en el asiento.`
                      : `Es el precio normal${precioTexto === "" ? `, ${formatearBs(precioNormal!)}` : ""}. Se puede cambiar solo para este cobro.`}
                  </p>
                </div>
              )}
              {modo === "hoja" && conAhorro && ahorroCerrado && <p className="hint">La recepción de ahorros está cerrada: la hoja se cobra sin ahorro.</p>}
              {ofreceNivelado && (
                <CampoAhorro id="ahorro-niv" etiqueta="Ahorro nivelado (opcional, Bs)" refe={ofreceActual ? undefined : ahorroRef} valor={nivCampo} valido={nivMonto !== null} soloLectura={bloqueado}
                  ayuda={deSemanas(lunesAtr) + ayudaAhorro(titularAhorro, nivDado, lunesAtr, "Vacío o 0: la nivelación va sin ahorro.")}
                  alEscribir={(t) => { setNivManual(t); setAvisoHabitual({}); cambioDeCobro(); }} />
              )}
              {ofreceActual && (
                <CampoAhorro id="ahorro" etiqueta={lunesAtr.length === 0 ? "Ahorro (opcional, Bs)" : lunesAct.length === 1 ? "Ahorro de la semana actual (opcional, Bs)" : "Ahorro de la actual y adelantadas (opcional, Bs)"}
                  refe={ahorroRef} valor={ahorroCampo} valido={ahorroMonto !== null} soloLectura={bloqueado}
                  ayuda={(lunesAtr.length ? deSemanas(lunesAct) : "") + ayudaAhorro(titularAhorro, actualDado, lunesAct, lunesAtr.length ? "Vacío o 0: la semana actual va sin ahorro." : undefined)}
                  alEscribir={(t) => { setAhorroManual(t); setAvisoHabitual({}); cambioDeCobro(); }} />
              )}
              {modo === "hoja" && conAhorro && (
                <div className="field">
                  {nuevoHabitual !== null && nuevoHabitual !== titularAhorro?.importe && fase === "edicion" && (
                    <button ref={guardarHabitualRef} type="button" className="enlace" disabled={guardandoHabitual} onClick={() => void cambiarHabitual(nuevoHabitual)}>
                      {guardandoHabitual ? "Guardando…" : `Guardar como ahorro habitual (${formatearBs(nuevoHabitual)} por semana)`}
                    </button>
                  )}
                  {!!titularAhorro?.importe && fase === "edicion" && (
                    <button ref={quitarHabitualRef} type="button" className="enlace" disabled={guardandoHabitual} onClick={() => void cambiarHabitual(null)}>Quitar el ahorro habitual</button>
                  )}
                  <p className={avisoHabitual.error ? "err" : "hint"} role="status">
                    {avisoHabitual.error ?? avisoHabitual.ok}
                    {avisoHabitual.quitado && ahorro + nivelado > 0 && ` Este cobro todavía lleva ${formatearBs(ahorro + nivelado)} de ahorro: bórralo si tampoco va.`}
                  </p>
                </div>
              )}
              {modo === "nivelacion" && fase === "edicion" && nivelando && aviso?.tipo === "falta" && vista.hayVendibles && (
                <button type="button" className="btn btn-secundario" onClick={() => { cambioDeCobro(); setNivelando(false); }}>Volver a las {deHojas ? "hojas" : "semanas"}</button>
              )}
            </div>
            <div className="total"><span className="tl">Total a cobrar</span><span className="tv" aria-live="polite">{sinAtrasadas && !mostrar ? "—" : formatearBs(totalPanel)}</span></div>
            <div className="panel-body">
              {(base || mostrar) && <EntraA cajas={cajas} valor={mostrar ? (mostrar.caja ?? "") : cajaSel} fijo={bloqueado} onChange={(c) => { setCaja(c); cambioDeCobro(); }} />}
              {(base || mostrar) && ahorroPanel + nivPanel > 0 && <EntraA cajas={cajas} tipo="ahorro" etiqueta="El ahorro entra a" valor={mostrar ? ((mostrar.modo === "hoja" && mostrar.cajaAhorro) || "") : cajaAhorroSel} fijo={bloqueado} onChange={(c) => { setCajaAhorro(c); cambioDeCobro(); }} />}
              <div className="field">
                <label htmlFor="efectivo">Efectivo recibido (Bs)</label>
                <input ref={efectivoRef} className="input cash num" id="efectivo" name="efectivo" inputMode="decimal" autoComplete="off" value={efectivoTxt}
                  aria-describedby="efectivo-h efectivo-err" aria-invalid={!!errEfectivo || undefined}
                  onChange={(e) => { setEfectivoTxt(e.target.value); setErrEfectivo(""); }} />
                <p className="hint" id="efectivo-h"><kbd>Enter</kbd> cobra cuando el efectivo cubre el total.</p>
                <p className="err" id="efectivo-err" role="alert">{errEfectivo}</p>
              </div>
              <div className={`change ${conEfectivo ? (faltan > 0 ? "bad" : "good") : ""}`}>
                <span className="cl">{faltan > 0 ? "Faltan" : "Vuelto"}</span>
                <span className="cv">{conEfectivo ? formatearBs(faltan > 0 ? faltan : vuelto(efectivo!, totalPanel)) : "—"}</span>
              </div>
              <div className="err" role="alert" id="cobro-falla">
                {falla && (
                  <>
                    <Icono nombre="circle-alert" />
                    <span>{falla?.texto}</span>
                    {falla?.sesion && <form action={salir}><button type="submit" className="enlace">Salir y entrar de nuevo</button></form>}
                  </>
                )}
              </div>
              {fase === "pendiente" ? (
                <div className="pend">
                  <p>{papel ? "Pulsa Reintentar: si ya estaba registrado, muestra sus recibos y no lo repite." : "Revisa Últimos cobros: si el cobro aparece ahí, ya está registrado."}</p>
                  <button type="button" className="btn btn-primary btn-big" aria-describedby="cobro-falla" onClick={() => void cobrar()}>Reintentar</button>
                  <button type="button" className="btn btn-secundario" disabled={!verificado} onClick={descartar}>
                    {verificado ? "Descartar" : "Descartar (revisando…)"}
                  </button>
                </div>
              ) : (
                <button type="button" className="btn btn-primary btn-big" disabled={(!puedeCobrar || !!sinAtrasadas) && fase !== "enviando"} aria-disabled={fase === "enviando" || undefined}
                  aria-describedby="cobro-falla" onClick={() => void cobrar()}>
                  {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : unidades && !sinAtrasadas ? `Cobrar ${formatearBs(totalPanel)}` : "Cobrar"}
                </button>
              )}
              <p className="saving-note" role="status">{fase === "enviando" ? "Guardando el cobro, no cierres la página." : ""}</p>
            </div>
            <div className="keys" aria-label="Atajos de teclado">
              <span><kbd>F2</kbd>Placa</span>{!anual && <span><kbd>F3</kbd>{porMes ? "Meses" : "Semanas"}</span>}
              <span><kbd>F4</kbd>Efectivo</span><span><kbd>Ctrl</kbd>+<kbd>Enter</kbd>Cobrar</span>
            </div>
          </>
        )}
      </aside>
      {puedeAnular && <AnularRecibos destino={anular ? { grupo: anular } : null} alCerrar={() => setAnular(null)} alAnular={alAnular} />}
      {paraImprimir && <RecibosImpresos recibos={paraImprimir.recibos} hoja={paraImprimir.hoja} />}
    </>
  );
}

function CampoAhorro({ id, etiqueta, refe, valor, valido, soloLectura, ayuda, alEscribir }: { id: string; etiqueta: string; refe?: React.RefObject<HTMLInputElement | null>; valor: string; valido: boolean; soloLectura: boolean; ayuda: string; alEscribir: (texto: string) => void }) {
  return (
    <div className="field">
      <label htmlFor={id}>{etiqueta}</label>
      <input ref={refe} className="input num" id={id} name={id} inputMode="decimal" autoComplete="off" value={valor} readOnly={soloLectura}
        aria-describedby={`${id}-h`} aria-invalid={!valido || undefined} onChange={(e) => alEscribir(e.target.value)} />
      <p className={valido ? "hint" : "err"} id={`${id}-h`}>{valido ? ayuda : "Escribe un monto como 10, 10,50 o 1.234,00."}</p>
    </div>
  );
}

// Pagadas, las que debe y el mínimo de la gestión mostrada. Con solo derecho al trabajo no hay mínimo.
function Cuenta({ datos, gestion }: { datos: DatosCobro; gestion: number }) {
  const c = cuentaDeSemanas(datos, gestion);
  const hoja = datos.cuenta; // solo vehículos de hoja de ruta
  return (
    <dl className="semanas-cuenta" aria-label={`Resumen de ${gestion}`}>
      <div><dt>Semanas pagadas</dt><dd>{c.pagadas}</dd></div>
      <div className={c.debe ? "debe" : undefined}><dt>Semanas que debe</dt><dd>{c.debe}</dd>
        {hoja?.desde_semana && <dd className="nota">Cuenta desde la semana {hoja.desde_semana}, cuando entró.</dd>}
        {c.anteriores > 0 && <dd className="nota">Además, {c.anteriores} de gestiones anteriores.</dd>}
      </div>
      {!!hoja?.minimo && (
        <div><dt>Mínimo para nivelación</dt><dd>{hoja.minimo}</dd>
          <dd className="nota">{hoja.faltan ? `${hoja.faltan === 1 ? "Le falta" : "Le faltan"} ${hoja.faltan}.` : "Ya lo cumple."}
            {!!hoja.faltan && hoja.reducido && ` Debe más de ${hoja.reducido.margen}. Baja a ${hoja.reducido.minimo} si paga ${hoja.reducido.paga}.`}</dd>
        </div>
      )}
      {(datos.cobra === "frecuencia_semanal" || datos.cobra === "frecuencia_camioneta") && <div><dt>Debe tener las</dt><dd>52</dd></div>}
    </dl>
  );
}

// Camioneta: las semanas sueltas quedan plegadas; las demás modalidades ven la rejilla como siempre.
function Sueltas({ plegada, children }: { plegada: boolean; children: React.ReactNode }) {
  return plegada ? <details className="sueltas"><summary>Elegir semanas sueltas</summary>{children}</details> : <>{children}</>;
}

function Linea({ t, v }: { t: string; v: string }) {
  return (
    <>
      <dt>{t}</dt>
      <dd>{v}</dd>
    </>
  );
}

function Confirmacion({ cobro, efectivo, modo, siguienteAnual, nuevoRef, alNuevo, alSeguir, imprimiendo, error, conHoja, alImprimir }: { cobro: Cobro; efectivo: number; modo: Modo; siguienteAnual: number | null; nuevoRef: React.RefObject<HTMLButtonElement | null>; alNuevo: () => void; alSeguir: () => void; imprimiendo: Papel | null; error: string; conHoja: boolean; alImprimir: (papel: Papel) => void }) {
  const total = Math.round(cobro.total * 100);
  const hojas = conHoja ? cobro.recibos.filter((r) => r.uso === "hoja" && !r.anulado).length : 0;
  const rollo = !conHoja || cobro.recibos.some((r) => r.uso !== "hoja"); // la hoja ya lleva su precio: sola, no hay recibo en rollo
  const estado = estadoCobro(cobro.recibos);
  // La siguiente anual solo se ofrece si es otra (antes de releer el vehículo, la primera que «debe» es la recién cobrada).
  const seguir = estado === "vigente" && (modo === "nivelacion" || (modo === "frecuencia_anual" && siguienteAnual !== null && siguienteAnual !== cobro.recibos[0]?.gestion));
  const otroRef = useRef<HTMLButtonElement>(null); // «Nuevo cobro» cuando no es lo principal
  // El botón puede aparecer después, al releer: el foco pasa a él solo si nadie lo movió a otro lado.
  useEffect(() => {
    if (seguir && (document.activeElement === otroRef.current || document.activeElement === document.body)) nuevoRef.current?.focus();
  }, [seguir, nuevoRef]);
  return (
    <div role="status">
      <div className={estado === "vigente" ? "ok-band" : "ok-band eg-anulado"}>
        <Icono nombre={estado === "vigente" ? "check" : "triangle-alert"} />
        <h2>{estado === "vigente" ? "Cobro registrado" : estado === "anulado" ? "Este cobro está anulado" : "Este cobro está anulado en parte"}</h2>
      </div>
      <div className="panel-body">
        {estado !== "vigente" && <p className="warn-txt">Se registró antes y después se {estado === "anulado" ? "anuló" : "anuló en parte"}: no hay vuelto que dar. Si el pago sigue en pie, cóbralo de nuevo con «Nuevo cobro».</p>}
        <dl className="rcpt" aria-label="Recibos emitidos">
          {cobro.recibos.map((r) => (
            <Recibo key={r.operacion_id} n={`${r.serie} ${String(r.numero).padStart(6, "0")}`} d={detalleDeRecibo(r)} a={formatearBs(Math.round(r.importe * 100))} anulado={r.anulado} />
          ))}
        </dl>
        {estado === "vigente" && <>
          <dl className="lines">
            <Linea t="Total" v={formatearBs(total)} />
            <Linea t="Efectivo recibido" v={formatearBs(efectivo)} />
          </dl>
          <div className="dlg-vuelto"><span>Vuelto</span><b>{formatearBs(efectivo - total)}</b></div>
        </>}
        {rollo && <button type="button" className="btn btn-primary" disabled={!!imprimiendo} onClick={() => alImprimir("recibo")}>
          {imprimiendo === "recibo" ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : "Imprimir recibo"}</button>}
        {hojas > 0 && <button type="button" className={rollo ? "btn btn-secundario" : "btn btn-primary"} disabled={!!imprimiendo} onClick={() => alImprimir("hoja")}>
          {imprimiendo === "hoja" ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : hojas > 1 ? `Imprimir ${hojas} hojas de ruta` : "Imprimir hoja de ruta"}</button>}
        <p className="err" role="alert">{error}</p>
        {/* Tras la nivelación, o si la volqueta debe otra gestión, lo siguiente es el mismo vehículo: el foco va ahí, y «Nuevo cobro» queda aparte. */}
        {seguir && <button key="seguir" ref={nuevoRef} type="button" className="btn btn-primary btn-big" onClick={alSeguir}>{modo === "nivelacion" ? `Seguir con las ${cobro.recibos[0]?.unidad ?? "semanas"}` : `Cobrar la gestión ${siguienteAnual}`}</button>}
        <button key="nuevo" ref={seguir ? otroRef : nuevoRef} type="button" className={seguir ? "btn btn-secundario" : "btn btn-primary btn-big"} onClick={alNuevo}>Nuevo cobro</button>
        <p className="hint"><kbd>Esc</kbd> o <kbd>F2</kbd> también empiezan un cobro nuevo.</p>
      </div>
    </div>
  );
}

function Recibo({ n, d, a, anulado }: { n: string; d: string; a: string; anulado: boolean }) {
  return (
    <>
      <dt>{n}{anulado && <span className="tag-void">Anulado</span>}</dt>
      <dd className="d">{d}</dd>
      <dd className="a">{a}</dd>
    </>
  );
}
