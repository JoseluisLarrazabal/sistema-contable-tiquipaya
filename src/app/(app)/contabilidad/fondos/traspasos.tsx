"use client";

import { useRef, useState } from "react";
import { createPortal, flushSync } from "react-dom";
import Link from "next/link";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto } from "@/lib/dinero";
import { imprimirComo } from "@/lib/imprimir";
import { Emblema } from "@/components/recibos-impresos";
import { rutaAsiento } from "@/lib/libros";
import { SelectorCuenta } from "../../configuracion/conceptos/selector-cuenta";
import { guardarCuentaTraspaso, registrarTraspasoFondo } from "./acciones";

export type TraspasoFondo = { asiento_id: string; numero: number; fecha: string; desde: string; desde_nombre: string; hacia: string; hacia_nombre: string; importe: number; motivo: string; anulado: boolean };
type Opcion = { codigo: string; nombre: string };

export function NuevoTraspaso({ fondos, hoy }: { fondos: Opcion[]; hoy: string }) {
  // La misma clave mientras no se confirme el registro: repetir el envío tras un corte no lo duplica.
  const clave = useRef<string | null>(null);
  const enviar = (f: FormData) => { f.set("clave", clave.current ??= crypto.randomUUID()); return registrarTraspasoFondo(f); };
  const fondo = (name: "desde" | "hacia", etiqueta: string) => (
    <div className="field">
      <label htmlFor={`tf-${name}`}>{etiqueta}</label>
      <select id={`tf-${name}`} name={name} className="input" defaultValue="" required>
        <option value="">Elige el fondo…</option>
        {fondos.map((f) => <option key={f.codigo} value={f.codigo}>{f.codigo} · {f.nombre}</option>)}
      </select>
      <ErrorCampo name={name} />
    </div>
  );
  return (
    <FormAccion accion={enviar} boton="Registrar traspaso" alGuardar={() => { clave.current = null; }}>
      {fondo("desde", "Sale de")}
      {fondo("hacia", "Va a")}
      <Campo id="tf-importe" name="importe" etiqueta="Importe (Bs)" inputMode="decimal" autoComplete="off" required />
      <Campo id="tf-fecha" name="fecha" type="date" etiqueta="Fecha" defaultValue={hoy} max={hoy} required />
      <Campo id="tf-motivo" name="motivo" etiqueta="Motivo" maxLength={200} autoComplete="off" required />
    </FormAccion>
  );
}

export function CuentaTraspaso({ cuentas, actual }: { cuentas: Opcion[]; actual: string | null }) {
  return (
    <>
      <p className="hint">La misma cuenta va en el Debe, con el fondo del que sale, y en el Haber, con el fondo al que va. Así los ingresos y gastos del sindicato no cambian.</p>
      <FormAccion accion={guardarCuentaTraspaso} boton="Guardar cuenta" secundario>
        <SelectorCuenta key={actual} name="cuenta" etiqueta="Cuenta" cuentas={cuentas} inicial={actual} />
      </FormAccion>
    </>
  );
}

export function ListaTraspasos({ filas, org, actua }: { filas: TraspasoFondo[]; org: string; actua: boolean }) {
  const [hoja, setHoja] = useState<TraspasoFondo | null>(null);
  const [imprimiendo, setImprimiendo] = useState(false);
  const [error, setError] = useState("");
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
        <table className="tbl cta-tabla">
          <thead><tr><th scope="col">Fecha</th><th scope="col">Sale de</th><th scope="col">Va a</th><th scope="col" className="num">Importe Bs</th><th scope="col">Motivo</th><th scope="col" className="num">Asiento</th><th scope="col">Constancia</th></tr></thead>
          <tbody>
            {filas.length === 0 && <tr><td colSpan={7} className="vacio">Todavía no hay traspasos entre fondos.</td></tr>}
            {filas.map((t) => (
              <tr key={t.asiento_id}>
                <td>{formatearFecha(t.fecha)}</td><td>{t.desde_nombre}</td><td>{t.hacia_nombre}</td>
                <td className="num">{formatearMonto(aCentavos(Number(t.importe)))}</td><td>{t.motivo}</td>
                <td className="num"><Link href={rutaAsiento(t.asiento_id)}>{t.numero}</Link></td>
                <td>{t.anulado ? "Anulado" : <button type="button" className="enlace" disabled={imprimiendo} aria-label={`Imprimir la constancia del asiento ${t.numero}`} onClick={() => void imprimir(t)}>Imprimir</button>}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {actua && filas.length > 0 && <p className="hint">Para anular uno, búscalo por su número en <Link href="/contabilidad/asientos">Asientos manuales</Link>.</p>}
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
          <div className="arq-meta"><b>Asiento N.º {t.numero}</b><br />{formatearFecha(t.fecha)}</div>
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
