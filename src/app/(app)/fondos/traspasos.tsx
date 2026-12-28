"use client";

import { useRef, useState } from "react";
import { createPortal, flushSync } from "react-dom";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { AnularAsiento, type Asiento } from "@/components/anular-asiento";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { Icono } from "@/components/icono";
import { Emblema } from "@/components/recibos-impresos";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto, parsearMonto } from "@/lib/dinero";
import { imprimirComo } from "@/lib/imprimir";
import { anularTraspasoFondo, registrarTraspasoFondo } from "./acciones";

export type TraspasoFondo = { id: string; numero: number; fecha: string; desde: string; desde_nombre: string; hacia: string; hacia_nombre: string; importe: number; motivo: string; anulado: boolean; anulado_motivo: string | null };
export type Saldo = { codigo: string; nombre: string; activo: boolean; saldo: number };

const bs = (n: number) => formatearBs(aCentavos(Number(n)));

// Las tarjetas y el formulario van juntos: tocar un fondo lo pone en «Sale de».
export function Saldos({ fondos, sinFondo, actua, hoy }: { fondos: Saldo[]; sinFondo: number; actua: boolean; hoy: string }) {
  const [desde, setDesde] = useState("");
  const [hacia, setHacia] = useState("");
  const [importe, setImporte] = useState("");
  // La misma clave mientras no se confirme el registro: repetir el envío tras un corte no lo duplica.
  const clave = useRef<string | null>(null);
  const enviar = (f: FormData) => { f.set("clave", clave.current ??= crypto.randomUUID()); return registrarTraspasoFondo(f); };
  const limpiar = () => { clave.current = null; setDesde(""); setHacia(""); setImporte(""); };
  // En el teléfono el formulario queda bajo las tarjetas: el foco lo trae a la vista.
  const elegir = (codigo: string) => { setDesde(codigo); document.getElementById("tf-hacia")?.focus(); };
  const sale = fondos.find((f) => f.codigo === desde);
  const va = fondos.find((f) => f.codigo === hacia);
  const centavos = parsearMonto(importe);
  const quedan = sale && va && sale !== va && centavos ? { sale: aCentavos(Number(sale.saldo)) - centavos, va: aCentavos(Number(va.saldo)) + centavos } : null;
  const fondo = (name: "desde" | "hacia", etiqueta: string, valor: string, poner: (v: string) => void) => (
    <div className="field">
      <label htmlFor={`tf-${name}`}>{etiqueta}</label>
      <select id={`tf-${name}`} name={name} className="input" value={valor} onChange={(e) => poner(e.target.value)} required>
        <option value="">Elige el fondo…</option>
        {fondos.map((f) => <option key={f.codigo} value={f.codigo}>{f.codigo} · {f.nombre}</option>)}
      </select>
      <ErrorCampo name={name} />
    </div>
  );
  if (fondos.length === 0) return <p className="hint">Todavía no hay fondos. Se crean en <Link href="/configuracion/fondos">Configuración, Fondos</Link>.</p>;
  return (
    <>
      <ul className="cajas cajas-arq" aria-label="Saldo de cada fondo">
        {fondos.map((f) => {
          const cuerpo = (
            <>
              <span className="caja-nom">{f.nombre}<small>{f.codigo}{!f.activo && " · cerrado"}</small></span>
              <span className={`caja-fin${Number(f.saldo) < 0 ? " neg" : ""}`}><span>Saldo</span><b className="num">{bs(f.saldo)}</b></span>
            </>
          );
          return (
            <li key={f.codigo}>
              {actua ? <button type="button" className="caja-card" aria-pressed={desde === f.codigo} onClick={() => elegir(f.codigo)}>{cuerpo}</button> : <div className="caja-card">{cuerpo}</div>}
            </li>
          );
        })}
      </ul>
      {sinFondo !== 0 && <p className="hint">Aparte, sin fondo: {bs(sinFondo)}, de cobros y gastos que no se anotaron en ningún fondo.</p>}
      {actua && (
        <div className="caja">
          <h2>Nuevo traspaso</h2>
          <p className="hint">Toca un fondo de arriba o elígelo en «Sale de».</p>
          <FormAccion accion={enviar} boton="Registrar traspaso" alGuardar={limpiar}>
            {fondo("desde", "Sale de", desde, setDesde)}
            {fondo("hacia", "Va a", hacia, setHacia)}
            <Campo id="tf-importe" name="importe" etiqueta="Importe (Bs)" inputMode="decimal" autoComplete="off" value={importe} onChange={(e) => setImporte(e.target.value)} required />
            <Campo id="tf-fecha" name="fecha" type="date" etiqueta="Fecha" defaultValue={hoy} max={hoy} required />
            <Campo id="tf-motivo" name="motivo" etiqueta="Motivo" maxLength={200} autoComplete="off" required />
            <div className="frm-todo" role="status">
              {quedan && <p className="hint">Quedará: {sale!.nombre} {formatearBs(quedan.sale)} · {va!.nombre} {formatearBs(quedan.va)}</p>}
              {quedan && quedan.sale < 0 && <p className="warn"><Icono nombre="triangle-alert" /><span>{sale!.nombre} quedará en negativo. Puedes registrarlo igual.</span></p>}
            </div>
          </FormAccion>
        </div>
      )}
    </>
  );
}

export function ListaTraspasos({ filas, org, actua }: { filas: TraspasoFondo[]; org: string; actua: boolean }) {
  const [hoja, setHoja] = useState<TraspasoFondo | null>(null);
  const [imprimiendo, setImprimiendo] = useState(false);
  const [error, setError] = useState("");
  const [anular, setAnular] = useState<Asiento | null>(null);
  const ir = useRouter();
  const imprimir = async (t: TraspasoFondo) => {
    setImprimiendo(true);
    setError("");
    try {
      flushSync(() => setHoja(t));
      window.addEventListener("afterprint", () => setHoja(null), { once: true });
      await imprimirComo("documento");
    } catch {
      setHoja(null);
      setError("No se pudo abrir la impresión. Revisa la impresora y vuelve a intentarlo.");
    } finally {
      setImprimiendo(false);
    }
  };
  return (
    <>
      {error && <p className="err" role="alert">{error}</p>}
      <div className="recent" role="region" aria-label="Traspasos entre fondos" tabIndex={0}>
        <table className="tbl cta-tabla cta-mov fon-tabla">
          <thead><tr><th scope="col">N.º</th><th scope="col">Fecha</th><th scope="col">Sale de</th><th scope="col">Va a</th><th scope="col" className="num">Importe Bs</th><th scope="col">Motivo</th><th scope="col">Constancia</th></tr></thead>
          <tbody>
            {filas.length === 0 && <tr><td colSpan={7} className="vacio">Todavía no hay traspasos entre fondos.</td></tr>}
            {filas.map((t) => (
              <tr key={t.id} className={t.anulado ? "void" : undefined}>
                <td>{t.numero}</td><td>{formatearFecha(t.fecha)}</td><td>{t.desde_nombre}</td><td>{t.hacia_nombre}</td>
                <td className="num">{formatearMonto(aCentavos(Number(t.importe)))}</td>
                <td className="cta-que">{t.motivo}{t.anulado && <><br />Anulado: {t.anulado_motivo}</>}</td>
                <td>{t.anulado ? <span className="tag-void">Anulado</span> : (
                  <>
                    <button type="button" className="enlace" disabled={imprimiendo} aria-label={`Imprimir la constancia del traspaso ${t.numero}`} onClick={() => void imprimir(t)}>Imprimir</button>
                    {actua && <button type="button" className="enlace enlace-peligro" aria-label={`Anular el traspaso ${t.numero}`} onClick={() => setAnular({ id: t.id, numero: t.numero, fecha: t.fecha })}>Anular</button>}
                  </>
                )}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <AnularAsiento asiento={anular} alCerrar={() => setAnular(null)} alAnular={() => ir.refresh()} anular={anularTraspasoFondo}
        efecto="No se borra: queda en la lista como anulado y los saldos de los dos fondos vuelven a como estaban."
        textos={{
          titulo: `Anular el traspaso N.º ${anular?.numero}`,
          hecho: `Traspaso N.º ${anular?.numero} anulado`,
          nota: "El traspaso queda guardado, con el motivo de la anulación.",
          boton: "Anular el traspaso",
        }} />
      {hoja && createPortal(<Constancia t={hoja} org={org} />, document.body)}
    </>
  );
}

// Lo que firman quien lleva la caja y el delegado. Solo se ve al imprimir.
function Constancia({ t, org }: { t: TraspasoFondo; org: string }) {
  return (
    <div className="print-root" aria-hidden="true">
      <article className="arq-doc">
        <header className="arq-cab">
          <div className="doc-marca"><Emblema /><div><h1>Constancia de traspaso entre fondos</h1><p>{org}</p></div></div>
          <div className="arq-meta"><b>Traspaso N.º {t.numero}</b><br />{formatearFecha(t.fecha)}</div>
        </header>
        <dl className="arq-res">
          <dt>Sale del fondo</dt><dd>{t.desde_nombre}</dd>
          <dt>Va al fondo</dt><dd>{t.hacia_nombre}</dd>
          <dt className="fuerte">Importe</dt><dd className="fuerte">{formatearBs(aCentavos(Number(t.importe)))}</dd>
        </dl>
        <p className="arq-just">Motivo: {t.motivo}</p>
        <p className="arq-just">El dinero sigue en la misma caja o banco: solo cambia el fondo al que pertenece.</p>
        <div className="arq-firmas">
          <div><span>Responsable de caja</span><small>Nombre y firma</small></div>
          <div><span>Delegado</span><small>Nombre y firma</small></div>
        </div>
      </article>
    </div>
  );
}
