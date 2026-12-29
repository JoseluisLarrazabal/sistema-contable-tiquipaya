"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { Combobox } from "@/components/combobox";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { asientoVacio, esIngresoOGasto, leerLineas, LINEA_VACIA, MAX_LINEAS, ponerLineas, totales, validarAsiento, type CuentaOpcion, type EntradaAsiento, type Linea, type Reservada } from "@/lib/asientos-entrada";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto } from "@/lib/dinero";
import { tasaTexto, tasaDe } from "@/lib/tesoreria-entrada";
import { hoyIso as hoyContable } from "@/lib/fechas";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { consultarAsiento, registrarAsiento, releerOpciones, releerTasa, type DocAsiento } from "./acciones";
import type { Opciones } from "./datos";

// Dónde se registra de verdad lo de cada cuenta reservada, y qué no cambia si igual se usa aquí.
const DONDE: Record<Reservada, React.ReactNode> = {
  caja: <>Caja: recibo, egreso, <Link href="/caja/traspasos">traspaso</Link> o el <Link href="/caja/arqueo">arqueo</Link>, que asienta el faltante o el sobrante. El arqueo seguirá esperando el mismo efectivo.</>,
  sin_alta: <>Esta cuenta todavía no tiene su caja o banco dado de alta: se da de alta en <Link href="/configuracion/cajas">Configuración, Cajas</Link>. Hasta entonces el arqueo y el control de saldos no la miran, y el flujo de efectivo no la cuenta como efectivo.</>,
  banco: <>Banco: comisiones, intereses y otros movimientos en <Link href="/caja/banco">Movimientos del banco</Link>. La conciliación bancaria seguirá viendo los mismos movimientos.</>,
  deuda: <>Por cobrar, por pagar y garantías: en <Link href="/cuentas">Cuentas</Link>, desde la ficha de la deuda: rendir, retener o pasar a otra cuenta o persona. Lo que debe cada persona no cambia.</>,
  ahorro: <>Ahorro de los socios: en <Link href="/ahorros/consulta">Consulta de ahorros</Link>, desde el depósito: pasar a otro socio. El ahorro de cada socio no cambia.</>,
  inventario: <>Inventario: en Materiales, <Link href="/materiales/contar">Contar y ajustar</Link>. Las existencias no cambian.</>,
};

// La tasa contable de una fecha. valor: null = sin registrar; undefined = no se pudo leer.
type Tasa = { fecha: string; valor: number | null | undefined; de?: string };

export function Formulario({ usuario, inicial, alRegistrar }: { usuario: string; inicial: Opciones | null; alRegistrar: () => void }) {
  const [cat, setCat] = useState<Opciones | null>(inicial);
  const [tasa, setTasa] = useState<Tasa | null>(null);
  const nueva = useRef<number | null>(null); // línea cuya cuenta recibe el foco después de agregar o quitar
  // «Hoy» es la mayor de la del servidor y la del navegador: cat.hoy puede ser de ayer si la pantalla pasó la medianoche abierta.
  const fechaHoy = () => [cat?.hoy ?? "", hoyContable()].sort()[1];

  async function releer() {
    try {
      const r = await releerOpciones();
      if (r.ok) setCat(r.opciones);
    } catch (e) {
      unstable_rethrow(e);
    }
  }

  // Al montar y cuando Next vuelve a mostrar la pantalla oculta (p. ej. tras cambiar el plan o los fondos): opciones frescas.
  useEffect(() => {
    void releer(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
  }, []);

  const envio = useEnvio<EntradaAsiento, DocAsiento>({
    llave: "asiento-pendiente", usuario, vacia: asientoVacio(hoyContable()), que: "el asiento",
    validar: (e, reintento) => validarAsiento(e, fechaHoy(), reintento ? undefined : cat?.cuentas),
    registrar: registrarAsiento,
    consultar: consultarAsiento,
    alRegistrar,
    alRechazar: () => { void releer(); if (hayUsd) void leerTasa(f.fecha); }, // la cuenta o la tasa pudieron cambiar en otro puesto
    trasDescartar: "glosa",
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  const lineas = leerLineas(f.lineas) ?? [];
  const t = totales(lineas);
  const esUsd = (l: Linea) => cat?.cuentas.find((c) => c.codigo === l.cuenta)?.moneda === "USD";
  const hayUsd = lineas.some(esUsd);
  const tasaDelDia = tasa?.fecha === f.fecha ? tasa : null; // null = todavía leyendo

  async function leerTasa(fecha: string) {
    try {
      const r = await releerTasa(fecha);
      setTasa({ fecha, valor: r.ok ? r.valor : undefined, de: r.ok ? r.de : undefined });
    } catch (e) {
      unstable_rethrow(e);
      setTasa({ fecha, valor: undefined });
    }
  }

  // Con una línea en dólares, y al volver a mostrarse la pantalla (p. ej. tras registrar la tasa).
  useEffect(() => {
    if (hayUsd) void leerTasa(f.fecha);
  }, [hayUsd, f.fecha]);

  // La tasa que ve la persona viaja con las líneas en dólares; un reintento repite lo que ya se envió.
  const enviar = () => envio.enviar(fase !== "edicion" ? undefined
    : { lineas: ponerLineas(lineas.map((l) => ({ ...l, tc: esUsd(l) ? String(tasaDelDia?.valor ?? "") : "" }))) });

  useEffect(() => {
    if (nueva.current === null) return;
    document.getElementById(id(`l${nueva.current}-cuenta`))?.focus();
    nueva.current = null;
  });

  const ponerTodas = (l: Linea[]) => poner({ lineas: ponerLineas(l) });
  const cambiar = (i: number, cambio: Partial<Linea>) => ponerTodas(lineas.map((l, j) => (j === i ? { ...l, ...cambio } : l)));

  if (fase === "hecho" && doc) {
    return (
      <div className="caja cta-hecho" role="status">
        <p className={doc.anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={doc.anulado ? "triangle-alert" : "check"} />
          <span>Asiento N.º {doc.asiento_numero} del {formatearFecha(doc.fecha)} {doc.anulado ? "se registró y después se anuló" : "registrado"} por {formatearBs(aCentavos(doc.importe))}.</span></p>
        <p><Link href={`/contabilidad/asientos?mes=${doc.fecha.slice(0, 7)}`}>Verlo en la lista de su mes</Link></p>
        <p><button type="button" className="btn btn-primary" autoFocus onClick={envio.nuevo}>Registrar otro</button></p>
      </div>
    );
  }

  return (
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void enviar(); }}>
      <h2 className="sec">Nuevo asiento</h2>
      <p className="hint">Para devengos y ajustes. La depreciación se registra en «Activos fijos»: aquí quedaría dos veces. Los saldos iniciales van en <Link href="/contabilidad/apertura">Saldos de apertura</Link>.</p>
      {!cat && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer las cuentas. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>}
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={id("fecha")}>Fecha</label>
          <FechaTexto id={id("fecha")} className="input" value={f.fecha} max={fechaHoy()} readOnly={!editable} aria-invalid={invalido("fecha")} aria-describedby={desc("fecha")} onChange={(e) => poner({ fecha: e.target.value })} />
        </div>
        <div className="field">
          <label htmlFor={id("respaldo")}>Respaldo</label>
          <input id={id("respaldo")} className="input" maxLength={200} autoComplete="off" value={f.respaldo} readOnly={!editable} aria-invalid={invalido("respaldo")} aria-describedby={desc("respaldo")}
            placeholder="Acta, factura o «sin respaldo»" onChange={(e) => poner({ respaldo: e.target.value })} />
        </div>
      </div>
      <div className="field">
        <label htmlFor={id("glosa")}>Glosa</label>
        <textarea id={id("glosa")} className="input eg-glosa" maxLength={500} value={f.glosa} readOnly={!editable} aria-invalid={invalido("glosa")} aria-describedby={desc("glosa")} onChange={(e) => poner({ glosa: e.target.value })} />
      </div>

      {lineas.map((l, i) => (
        <LineaAsiento key={i} i={i} l={l} cat={cat} envio={envio} total={lineas.length} tasa={tasaDelDia} reintentarTasa={() => void leerTasa(f.fecha)} fecha={f.fecha}
          cambiar={(c) => cambiar(i, c)}
          quitar={() => { nueva.current = Math.max(0, i - 1); ponerTodas(lineas.filter((_, j) => j !== i)); }} />
      ))}
      {editable && lineas.length < MAX_LINEAS && (
        <p><button type="button" className="btn" onClick={() => { nueva.current = lineas.length; ponerTodas([...lineas, LINEA_VACIA]); }}>Agregar línea</button></p>
      )}

      <div className="asi-totales" id={id("lineas")} tabIndex={-1}>
        <dl>
          <div><dt>Debe</dt><dd className="num">{formatearMonto(t.debe)}</dd></div>
          <div><dt>Haber</dt><dd className="num">{formatearMonto(t.haber)}</dd></div>
          <div><dt>Diferencia</dt><dd className="num">{formatearMonto(Math.abs(t.diferencia))}</dd></div>
        </dl>
        <p className={t.diferencia === 0 && t.debe > 0 ? "okmsg" : t.diferencia === 0 ? "hint" : "eg-quedaria bad"} role="status">
          {t.diferencia === 0 ? (t.debe > 0 ? "Cuadra." : "Escribe los importes.") : `No cuadra: falta en el ${t.diferencia > 0 ? "Haber" : "Debe"}.`}
        </p>
      </div>

      <PieEnvio envio={envio} bloqueado={!cat || (hayUsd && !tasaDelDia)} boton={t.diferencia === 0 && t.debe > 0 ? `Registrar asiento de ${formatearBs(t.debe)}` : "Registrar asiento"} />
    </form>
  );
}

function LineaAsiento({ i, l, cat, envio, total, tasa, reintentarTasa, fecha, cambiar, quitar }: {
  i: number; l: Linea; cat: Opciones | null; total: number; tasa: Tasa | null; reintentarTasa: () => void; fecha: string;
  envio: Pick<ReturnType<typeof useEnvio<EntradaAsiento, DocAsiento>>, "id" | "invalido" | "desc" | "editable">;
  cambiar: (c: Partial<Linea>) => void; quitar: () => void;
}) {
  const { id, invalido, desc, editable } = envio;
  const c: CuentaOpcion | undefined = cat?.cuentas.find((x) => x.codigo === l.cuenta);
  const aviso = id(`l${i}-aviso`);
  const campo = (k: string) => ({ id: id(`l${i}-${k}`), "aria-invalid": invalido(`l${i}-${k}`), "aria-describedby": desc(`l${i}-${k}`) });
  const texto = (k: "debe" | "haber" | "me", etiqueta: string, cambio: (v: string) => Partial<Linea>) => (
    <div className="field">
      <label htmlFor={id(`l${i}-${k}`)}>{etiqueta}</label>
      <input {...campo(k)} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={l[k]} readOnly={!editable} onChange={(e) => cambiar(cambio(e.target.value))} />
    </div>
  );
  return (
    <fieldset className="cta-linea asi-linea">
      <legend>Línea {i + 1}</legend>
      <div className="field frm-todo">
        <label htmlFor={id(`l${i}-cuenta`)}>Cuenta</label>
        <Combobox {...campo("cuenta")} aria-describedby={[desc(`l${i}-cuenta`), c?.reservada && aviso].filter(Boolean).join(" ") || undefined} value={l.cuenta} disabled={!editable}
          vacio="Elige la cuenta: escribe el código o el nombre" opciones={(cat?.cuentas ?? []).map((x) => ({ value: x.codigo, claves: [x.codigo, x.nombre], label: `${x.codigo} · ${x.nombre}${x.moneda === "USD" ? " (USD)" : ""}${x.reservada ? " (uso extraordinario)" : ""}` }))}
          onChange={(cuenta) => cambiar({ cuenta, fondo: "", persona: "", personaNombre: "", me: "", tc: "" })} />
        {/* Vacío mientras no haga falta: la región viva tiene que existir antes para que el lector de pantalla la anuncie. */}
        <p id={aviso} className="err asi-aviso" role="status">{c?.reservada && <><Icono nombre="triangle-alert" /><span>Solo usar esta cuenta en casos extraordinarios; su uso correcto no es en este apartado.<span className="hint">{DONDE[c.reservada]}</span></span></>}</p>
      </div>
      {texto("debe", "Debe (Bs)", (v) => ({ debe: v, haber: v ? "" : l.haber }))}
      {texto("haber", "Haber (Bs)", (v) => ({ haber: v, debe: v ? "" : l.debe }))}
      {esIngresoOGasto(c) && (
        <div className="field frm-todo">
          <label htmlFor={id(`l${i}-fondo`)}>Fondo</label>
          <select {...campo("fondo")} className="input" value={l.fondo} disabled={!editable} onChange={(e) => cambiar({ fondo: e.target.value })}>
            <option value="">Elige el fondo</option>
            {cat?.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
          </select>
        </div>
      )}
      {c?.moneda === "USD" && (
        <>
          {texto("me", "Dólares (USD)", (v) => ({ me: v }))}
          {!tasa ? <p className="hint frm-todo" role="status">Leyendo el tipo de cambio…</p>
            : typeof tasa.valor === "number" ? <p className="hint frm-todo" role="status">{tasa.de ? <>Última tasa: <b className="num">{tasaDe(tasa.valor, tasa.de)}</b>.</> : <>Tipo de cambio del {formatearFecha(fecha)}: <b className="num">{tasaTexto(tasa.valor)}</b> Bs por dólar.</>}</p>
            : (
              <p className="err frm-todo" role="alert"><Icono nombre="circle-alert" /><span>
                {tasa.valor === null
                  ? <>No hay ningún tipo de cambio registrado hasta el {formatearFecha(fecha)}.</>
                  : <>No se pudo leer el tipo de cambio. <button type="button" className="enlace" onClick={reintentarTasa}>Volver a leer</button></>}
              </span></p>
            )}
        </>
      )}
      {c?.persona && (
        <div className="frm-todo" id={id(`l${i}-persona`)} tabIndex={-1}>
          {l.persona ? (
            <p>Persona: <b>{l.personaNombre}</b>{" "}
              {editable && <button type="button" className="enlace" aria-label={`Cambiar la persona de la línea ${i + 1}`} onClick={() => cambiar({ persona: "", personaNombre: "" })}>Cambiar</button>}</p>
          ) : (
            <CajaBusqueda key={total} etiqueta="Persona" placeholder="Nombre, documento, código o placa" unaPorPersona ocupado={!editable}
              errorId={invalido(`l${i}-persona`) ? id("falla") : undefined}
              alElegir={(x) => cambiar({ persona: x.persona_id, personaNombre: x.nombre })} />
          )}
        </div>
      )}
      {editable && total > 2 && <button type="button" className="enlace enlace-peligro" aria-label={`Quitar la línea ${i + 1}`} onClick={quitar}>Quitar línea</button>}
    </fieldset>
  );
}
