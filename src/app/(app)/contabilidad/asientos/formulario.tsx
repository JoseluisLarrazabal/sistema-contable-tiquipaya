"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { Icono } from "@/components/icono";
import { asientoVacio, esIngresoOGasto, leerLineas, LINEA_VACIA, MAX_LINEAS, ponerLineas, totales, validarAsiento, type CuentaOpcion, type EntradaAsiento, type Linea } from "@/lib/asientos-entrada";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto } from "@/lib/dinero";
import { hoyContable } from "../../ahorros/datos";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { consultarAsiento, registrarAsiento, releerOpciones, type DocAsiento } from "./acciones";
import type { Opciones } from "./datos";

export function Formulario({ usuario, inicial, alRegistrar }: { usuario: string; inicial: Opciones | null; alRegistrar: () => void }) {
  const [cat, setCat] = useState<Opciones | null>(inicial);
  const nueva = useRef<number | null>(null); // línea cuya cuenta recibe el foco después de agregar o quitar
  const hoy = cat?.hoy ?? hoyContable();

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
    validar: (e, reintento) => validarAsiento(e, hoy, reintento ? undefined : cat?.cuentas),
    registrar: registrarAsiento,
    consultar: consultarAsiento,
    alRegistrar,
    alRechazar: () => void releer(),
    trasDescartar: "glosa",
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  const lineas = leerLineas(f.lineas) ?? [];
  const t = totales(lineas);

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
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(); }}>
      <h2 className="sec">Nuevo asiento</h2>
      <p className="hint">Para devengos, depreciación y ajustes. El dinero de cajas y bancos se mueve con recibo, egreso o traspaso; las deudas, desde Cuentas; el ahorro, desde Ahorros.</p>
      {!cat && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer las cuentas. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>}
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={id("fecha")}>Fecha</label>
          <input id={id("fecha")} type="date" className="input" value={f.fecha} max={hoy} readOnly={!editable} aria-invalid={invalido("fecha")} aria-describedby={desc("fecha")} onChange={(e) => poner({ fecha: e.target.value })} />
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
        <LineaAsiento key={i} i={i} l={l} cat={cat} envio={envio} total={lineas.length}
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

      <PieEnvio envio={envio} bloqueado={!cat} boton={t.diferencia === 0 && t.debe > 0 ? `Registrar asiento de ${formatearBs(t.debe)}` : "Registrar asiento"} />
    </form>
  );
}

function LineaAsiento({ i, l, cat, envio, total, cambiar, quitar }: {
  i: number; l: Linea; cat: Opciones | null; total: number;
  envio: Pick<ReturnType<typeof useEnvio<EntradaAsiento, DocAsiento>>, "id" | "invalido" | "desc" | "editable">;
  cambiar: (c: Partial<Linea>) => void; quitar: () => void;
}) {
  const { id, invalido, desc, editable } = envio;
  const c: CuentaOpcion | undefined = cat?.cuentas.find((x) => x.codigo === l.cuenta);
  const campo = (k: string) => ({ id: id(`l${i}-${k}`), "aria-invalid": invalido(`l${i}-${k}`), "aria-describedby": desc(`l${i}-${k}`) });
  const texto = (k: "debe" | "haber" | "me" | "tc", etiqueta: string, cambio: (v: string) => Partial<Linea>) => (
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
        <select {...campo("cuenta")} className="input" value={l.cuenta} disabled={!editable}
          onChange={(e) => {
            const elegida = cat?.cuentas.find((x) => x.codigo === e.target.value);
            cambiar({ cuenta: e.target.value, fondo: "", persona: "", personaNombre: "", me: elegida?.reexpresion ? "0" : "", tc: "" });
          }}>
          <option value="">Elige la cuenta</option>
          {cat?.cuentas.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}{x.moneda === "USD" ? " (USD)" : ""}</option>)}
        </select>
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
          {!c.reexpresion && texto("me", "Dólares (USD)", (v) => ({ me: v }))}
          {texto("tc", "Tasa (Bs por dólar)", (v) => ({ tc: v }))}
          {c.reexpresion && <p className="hint frm-todo">Solo reexpresión: cambia el valor en Bs de la caja y sus dólares quedan igual. La otra línea va a una cuenta de ingreso o gasto.</p>}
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
