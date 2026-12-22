"use client";

import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { createPortal } from "react-dom";
import { AJUSTE_CERO, LIMITE_AJUSTE_MM, camposHR, dosDecimales, formatoDe, parsearAjuste, partesFecha, periodoDe, type Ajuste, type ReciboImpreso } from "@/lib/impresion";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { montoEnLetras } from "@/lib/letras";

// Calibración por puesto: desplazamiento x/y en mm, en localStorage.
const CLAVE = "impresion:ajuste";
const EVENTO = "impresion:ajuste";
const suscribir = (cb: () => void) => {
  window.addEventListener("storage", cb);
  window.addEventListener(EVENTO, cb);
  return () => { window.removeEventListener("storage", cb); window.removeEventListener(EVENTO, cb); };
};
const leer = () => { try { return localStorage.getItem(CLAVE) ?? ""; } catch { return ""; } };

export function useAjuste(): [Ajuste, (a: Ajuste) => void] {
  const raw = useSyncExternalStore(suscribir, leer, () => "");
  const guardar = (a: Ajuste) => {
    try { localStorage.setItem(CLAVE, JSON.stringify(a)); } catch { /* sin almacenamiento: vale solo para esta impresión */ }
    window.dispatchEvent(new Event(EVENTO));
  };
  return [parsearAjuste(raw), guardar];
}

// Un recibo por hoja carta. Se pinta en el body (portal) y solo se ve al imprimir: la pantalla del cajero queda oculta con @media print.
export function RecibosImpresos({ recibos, ajuste }: { recibos: ReciboImpreso[]; ajuste: Ajuste }) {
  return createPortal(
    <div className="print-root" aria-hidden="true">
      {recibos.map((r, i) => {
        const formato = formatoDe(r.serie);
        const ticket = formato === "ah";
        const clase = ticket ? "pag pag-ticket" : formato === "eg" || formato === "ing" ? "pag pag-eg" : "pag";
        const sello = ticket ? "sello-ticket" : `sello-${formato === "ing" ? "eg" : r.serie.toLowerCase()}`;
        return (
          <section className={clase} key={`${r.operacion_id}-${i}`}>
            <div className="cal" style={{ transform: `translate(${ajuste.x}mm, ${ajuste.y}mm)` }}>
              {formato === "hr" ? <HojaRuta r={r} /> : formato === "eg" ? <Egreso r={r} /> : formato === "ing" ? <Ingreso r={r} /> : <Ahorro r={r} />}
              {(r.anulado || r.copia) && <div className={`sello ${sello}`}>{r.anulado ? "ANULADO" : "COPIA"}</div>}
            </div>
          </section>
        );
      })}
    </div>,
    document.body,
  );
}

function HojaRuta({ r }: { r: ReciboImpreso }) {
  return (
    <>
      {camposHR(r).map((c, i) => (
        <span key={i} className={["t", c.serif && "serif", c.normal && "n", c.girado && "g"].filter(Boolean).join(" ")}
          style={{ left: `${c.x}pt`, top: `${c.y}pt`, fontSize: `${c.s}pt` }}>{c.t}</span>
      ))}
    </>
  );
}

// Entero si es entero; si no, sin ceros de más y sin perder decimales (la columna guarda hasta 4).
const cantidadCorta = (n: number) => (Number.isInteger(n) ? String(n) : String(Number(n.toFixed(4))));
// El render no puede lanzar: la BD ya rechaza los totales fuera de rango antes de registrar la impresión.
const letras = (n: number) => { try { return montoEnLetras(n); } catch { return ""; } };

const LUGAR = "Tiquipaya"; // pendiente: configurable por organización

function Ahorro({ r }: { r: ReciboImpreso }) {
  // Ticket térmico de 80 mm x 80 mm (DEC-06 / COM-01). El formato de hoja carta anterior se reemplaza por este ticket.
  const f = partesFecha(r.fecha);
  const placa = r.placa ? r.placa.replace(/^(\d+)([A-Z]+)$/, "$1 $2") : "";
  return (
    <article className="tk">
      <header className="tk-head"><b>RECIBO-COBRO</b><span>N.° {r.numero_texto}</span></header>
      <div className="tk-row"><span>{LUGAR}, {f.larga}</span><span>{r.hora}</span></div>
      <div className="tk-row"><span>Señor(es): <b>{(r.titular ?? "").toUpperCase()}</b></span></div>
      <div className="tk-row"><span>Placa: <b>{placa}</b></span>{r.linea && <span>Línea: <b>{r.linea}</b></span>}</div>
      {r.semana !== null && <div>Semana {r.semana}{r.gestion !== null ? ` · Gestión ${r.gestion}` : ""}</div>}
      <table className="tk-tabla">
        <caption className="sr">Detalle del cobro</caption>
        <thead><tr><th>Cód.</th><th>Descripción</th><th className="num">Cant.</th><th className="num">P.Unit</th><th className="num">Importe</th></tr></thead>
        <tbody>
          <tr>
            <td>{r.concepto_codigo}</td>
            <td>{r.concepto_nombre.toUpperCase()}</td>
            <td className="num">{cantidadCorta(r.cantidad)}</td>
            <td className="num">{dosDecimales(r.precio)}</td>
            <td className="num">{dosDecimales(r.importe)}</td>
          </tr>
        </tbody>
      </table>
      <div className="tk-letras"><b>Son:</b> {letras(r.total)}</div>
      <div className="tk-total"><span>TOTAL Bs</span><b>{dosDecimales(r.total)}</b></div>
    </article>
  );
}

// Comprobante de egreso: hoja carta completa, diseño propio (no hay formulario preimpreso). Flujo normal dentro de la página; importes en Bs con coma
// decimal, como la pantalla (HR y AH siguen con punto: copian formularios del sindicato).
function Egreso({ r }: { r: ReciboImpreso }) {
  const f = partesFecha(r.fecha);
  return (
    <article className="eg-doc">
      <header className="eg-doc-cab">
        <div>
          <h1>Comprobante de egreso</h1>
          <p>{LUGAR}, {f.larga} · {r.hora}</p>
        </div>
        <p className="eg-doc-num"><span>N.º</span> EG {r.numero_texto}</p>
      </header>
      <dl className="eg-doc-datos">
        <dt>Se paga a</dt><dd className="fuerte">{r.beneficiario}</dd>
        <dt>Concepto</dt><dd>{r.concepto_nombre}</dd>
        <dt>Caja</dt><dd>{r.caja_nombre}</dd>
        <dt>Fondo</dt><dd>{r.fondo_codigo ? `${r.fondo_codigo} · ${r.fondo_nombre}` : "Sin fondo"}</dd>
        <dt>Glosa</dt><dd className="glosa">{r.glosa}</dd>
        <dt>Respaldo</dt><dd>{r.respaldo}</dd>
      </dl>
      <table className="eg-doc-monto">
        <caption className="sr">Importes del comprobante</caption>
        <tbody>
          <tr className="neto"><th scope="row">Importe entregado, Bs</th><td>{formatearMonto(aCentavos(r.total))}</td></tr>
        </tbody>
      </table>
      <p className="eg-doc-letras"><b>Son:</b> {letras(r.total)}</p>
      <div className="eg-doc-firmas">
        <div><span>Entregué conforme</span><small>Nombre, firma y C.I.</small></div>
        <div><span>Recibí conforme</span><small>{r.beneficiario} · firma y C.I.</small></div>
      </div>
    </article>
  );
}

// Recibo de ingreso: hermano del comprobante de egreso (mismo papel, mismas clases). «Recibí de» es el pagador guardado al registrar; con vehículo salen placa y línea.
// Sirve para otros ingresos, reposiciones, nivelación y frecuencias (estas dos no tienen glosa propia: se imprime el nombre del concepto).
function Ingreso({ r }: { r: ReciboImpreso }) {
  const f = partesFecha(r.fecha);
  const periodo = periodoDe(r);
  const pagador = r.pagador ?? r.titular ?? "";
  return (
    <article className="eg-doc">
      <header className="eg-doc-cab">
        <div>
          <h1>Recibo de ingreso</h1>
          <p>{LUGAR}, {f.larga} · {r.hora}</p>
        </div>
        <p className="eg-doc-num"><span>N.º</span> {r.serie} {r.numero_texto}</p>
      </header>
      <dl className="eg-doc-datos">
        <dt>Recibí de</dt><dd className="fuerte">{pagador || "—"}</dd>
        {r.placa && <><dt>Placa</dt><dd>{r.placa.replace(/^(\d+)([A-Z]+)$/, "$1 $2")}{r.linea ? ` · Línea ${r.linea}` : ""}</dd></>}
        <dt>Concepto</dt><dd>{r.concepto_nombre}</dd>
        <dt>Cantidad</dt><dd>{cantidadCorta(r.cantidad)} × Bs {formatearMonto(aCentavos(r.precio))}</dd>
        {periodo && <><dt>Periodo</dt><dd>{periodo}</dd></>}
        <dt>Caja</dt><dd>{r.caja_nombre}</dd>
        {r.fondo_codigo && <><dt>Fondo</dt><dd>{r.fondo_codigo} · {r.fondo_nombre}</dd></>}
        <dt>Glosa</dt><dd className="glosa">{r.glosa || r.concepto_nombre}</dd>
        {r.respaldo && <><dt>Respaldo</dt><dd>{r.respaldo}</dd></>}
      </dl>
      <table className="eg-doc-monto">
        <caption className="sr">Importes del recibo</caption>
        <tbody>
          <tr className="neto"><th scope="row">Importe recibido, Bs</th><td>{formatearMonto(aCentavos(r.total))}</td></tr>
        </tbody>
      </table>
      <p className="eg-doc-letras"><b>Son:</b> {letras(r.total)}</p>
      <div className="eg-doc-firmas">
        <div><span>Recibí conforme</span><small>Nombre y firma</small></div>
        <div><span>Entregué conforme</span><small>{pagador} · firma y C.I.</small></div>
      </div>
    </article>
  );
}

export function DialogoAjuste({ abierto, alCerrar, ajuste, alGuardar }: { abierto: boolean; alCerrar: () => void; ajuste: Ajuste; alGuardar: (a: Ajuste) => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  const [x, setX] = useState(String(ajuste.x));
  const [y, setY] = useState(String(ajuste.y));
  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (abierto && !d.open) d.showModal();
    if (!abierto && d.open) d.close();
  }, [abierto]);
  const num = (t: string) => (t.trim() !== "" && Number.isFinite(Number(t)) && Math.abs(Number(t)) <= LIMITE_AJUSTE_MM ? Number(t) : null);
  const nx = num(x.replace(",", "."));
  const ny = num(y.replace(",", "."));
  const valido = nx !== null && ny !== null;
  return (
    <dialog ref={ref} className="dlg-ajuste" onClose={alCerrar} aria-labelledby="ajuste-t">
      <form method="dialog" onSubmit={(e) => { e.preventDefault(); if (valido) { alGuardar({ x: nx, y: ny }); alCerrar(); } }}>
        <h2 id="ajuste-t" className="sec">Ajustar impresión</h2>
        <p className="hint">Desplaza todo lo impreso en este puesto, en milímetros. Positivo: a la derecha y hacia abajo. Se guarda en este navegador.</p>
        <div className="field"><label htmlFor="aj-x">Horizontal (mm)</label>
          <input id="aj-x" className="input num" inputMode="decimal" autoComplete="off" value={x} onChange={(e) => setX(e.target.value)} aria-invalid={nx === null || undefined} /></div>
        <div className="field"><label htmlFor="aj-y">Vertical (mm)</label>
          <input id="aj-y" className="input num" inputMode="decimal" autoComplete="off" value={y} onChange={(e) => setY(e.target.value)} aria-invalid={ny === null || undefined} /></div>
        {!valido && <p className="err" role="alert">Escribe números entre -{LIMITE_AJUSTE_MM} y {LIMITE_AJUSTE_MM}.</p>}
        <div className="dlg-botones">
          <button type="button" className="btn" onClick={() => { setX(String(AJUSTE_CERO.x)); setY(String(AJUSTE_CERO.y)); }}>Restablecer</button>
          <button type="button" className="btn" onClick={alCerrar}>Cancelar</button>
          <button type="submit" className="btn btn-primary" disabled={!valido}>Guardar</button>
        </div>
      </form>
    </dialog>
  );
}
