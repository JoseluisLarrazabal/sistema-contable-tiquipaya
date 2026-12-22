"use client";

import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { createPortal } from "react-dom";
import { AJUSTE_CERO, LIMITE_AJUSTE_MM, camposHR, detalleFrecuencia, dosDecimales, formatoDe, parsearAjuste, partesFecha, periodoDe, type Ajuste, type ReciboImpreso } from "@/lib/impresion";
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
        const formato = r.frecuencia ? "ah" : formatoDe(r.serie); // la frecuencia copia el recibo de ahorro, con su propia serie
        return (
          <section className={formato === "eg" || formato === "ing" ? "pag pag-eg" : r.frecuencia ? "pag pag-fr" : "pag"} key={`${r.operacion_id}-${i}`}>
            <div className="cal" style={{ transform: `translate(${ajuste.x}mm, ${ajuste.y}mm)` }}>
              {r.frecuencia ? <Frecuencia r={r} /> : formato === "hr" ? <HojaRuta r={r} /> : formato === "eg" ? <Egreso r={r} /> : formato === "ing" ? <Ingreso r={r} /> : <Ahorro r={r} />}
              {(r.anulado || r.copia) && <div className={`sello sello-${formato === "ing" ? "eg" : formato}`}>{r.anulado ? "ANULADO" : "COPIA"}</div>}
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

const T = ({ x, y, s = 8, b, children }: { x: number; y: number; s?: number; b?: boolean; children: React.ReactNode }) => (
  <span className={b ? "t" : "t n"} style={{ left: `${x}pt`, top: `${y}pt`, fontSize: `${s}pt` }}>{children}</span>
);
const R = ({ x, y, w, h }: { x: number; y: number; w: number; h: number }) => <i className="caja" style={{ left: `${x}pt`, top: `${y}pt`, width: `${w}pt`, height: `${h}pt` }} />;

// Entero si es entero; si no, sin ceros de más y sin perder decimales (la columna guarda hasta 4).
const cantidadCorta = (n: number) => (Number.isInteger(n) ? String(n) : String(Number(n.toFixed(4))));
// El render no puede lanzar: la BD ya rechaza los totales fuera de rango antes de registrar la impresión.
const letras = (n: number) => { try { return montoEnLetras(n); } catch { return ""; } };

const LUGAR = "Tiquipaya"; // pendiente: configurable por organización

// Cabecera del RECIBO-COBRO (ahorro y frecuencia): número, semana y gestión, y el recuadro de lugar, señor, línea y placa.
function CabeceraCobro({ r, semana, gestion }: { r: ReciboImpreso; semana: number | null | undefined; gestion: number | null | undefined }) {
  const f = partesFecha(r.fecha);
  return (
    <>
      {/* El logo del Sindicato va en (66, 12), ≈ 200 x 120 pt: configurable más adelante, no está en el repositorio. */}
      <R x={390} y={38} w={192} h={20} />
      <T x={395} y={43} b>RECIBO N°</T><T x={450} y={43} s={9} b>{r.numero_texto}</T>
      <T x={229} y={59} s={11} b>RECIBO-COBRO</T>
      <T x={438} y={77}>Semana</T><T x={474} y={77} b>{semana}</T><T x={494} y={77}>Gestión</T><T x={530} y={77} b>{gestion}</T>
      <R x={26} y={90} w={556} h={40} />
      <T x={50} y={101}>Lugar y Fecha :</T><T x={132} y={101}>{LUGAR}, {f.larga}</T>
      <T x={390} y={95}>{r.hora}</T><T x={420} y={95}>Linea:</T><T x={450} y={95} b>{r.linea ?? ""}</T>
      <T x={50} y={113}>Señor(es) :</T><T x={132} y={113} b>{(r.titular ?? "").toUpperCase()}</T>
      <T x={420} y={113}>Placa</T><T x={450} y={113} b>{r.placa ? r.placa.replace(/^(\d+)([A-Z]+)$/, "$1 $2") : ""}</T>
    </>
  );
}

function Ahorro({ r }: { r: ReciboImpreso }) {
  return (
    <>
      <CabeceraCobro r={r} semana={r.semana} gestion={r.gestion} />
      <R x={26} y={132} w={556} h={54} />
      <i className="linea-h" style={{ left: "26pt", top: "148pt", width: "556pt" }} />
      {[104, 398, 456, 512].map((x) => <i key={x} className="linea-v" style={{ left: `${x}pt`, top: "132pt", height: "54pt" }} />)}
      <T x={35} y={136}>Codigo</T><T x={126} y={136}>Descripciòn</T><T x={402} y={136}>Canti</T><T x={462} y={136}>P.Unit</T><T x={516} y={136}>Importe Bs.</T>
      <T x={30} y={152}>{r.concepto_codigo}</T><T x={108} y={152}>{r.concepto_nombre.toUpperCase()}</T>
      <T x={410} y={152}>{cantidadCorta(r.cantidad)}</T><T x={488} y={152}>{dosDecimales(r.precio)}</T><T x={554} y={152}>{dosDecimales(r.importe)}</T>
      <T x={35} y={198} b>Son:</T><T x={60} y={198} b>{letras(r.total)}</T>
      <R x={424} y={192} w={158} h={40} />
      <i className="linea-h" style={{ left: "424pt", top: "211pt", width: "158pt" }} />
      <T x={428} y={198}>T. PARCIAL</T><T x={560} y={198}>{dosDecimales(r.total)}</T>
      <T x={428} y={217} b>TOTAL</T><T x={558} y={217} b>{dosDecimales(r.total)}</T>
    </>
  );
}

// Recibo de frecuencia: el mismo RECIBO-COBRO, con la tabla en flujo porque la lista de semanas (hasta 53) ocupa varias líneas y empuja el total.
function Frecuencia({ r }: { r: ReciboImpreso }) {
  return (
    <>
      <CabeceraCobro r={r} semana={r.semana_cobro} gestion={r.gestion_cobro} />
      <div className="rc-cuerpo">
        <table className="rc-tabla">
          <thead><tr><th>Codigo</th><th>Descripciòn</th><th>Canti</th><th>P.Unit</th><th>Importe Bs.</th></tr></thead>
          <tbody><tr>
            <td>{r.concepto_codigo}</td>
            <td>{r.concepto_nombre.toUpperCase()}<br />{detalleFrecuencia(r)}</td>
            <td className="num">{dosDecimales(r.cantidad)}</td><td className="num">{dosDecimales(r.precio)}</td><td className="num">{dosDecimales(r.importe)}</td>
          </tr></tbody>
        </table>
        <div className="rc-pie">
          <p><b>Son: {letras(r.total)}</b></p>
          <dl><dt>T. PARCIAL</dt><dd>{dosDecimales(r.total)}</dd><dt className="rc-total">TOTAL</dt><dd className="rc-total">{dosDecimales(r.total)}</dd></dl>
        </div>
      </div>
    </>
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
// Sirve para otros ingresos, reposiciones y la nivelación de hojas (sin glosa propia: se imprime el nombre del concepto).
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
        {!r.lineas && <><dt>Concepto</dt><dd>{r.concepto_nombre}</dd>
        <dt>Cantidad</dt><dd>{cantidadCorta(r.cantidad)} × Bs {formatearMonto(aCentavos(r.precio))}</dd></>}
        {periodo && <><dt>Periodo</dt><dd>{periodo}</dd></>}
        <dt>Caja</dt><dd>{r.caja_nombre}</dd>
        {r.fondo_codigo && <><dt>Fondo</dt><dd>{r.fondo_codigo} · {r.fondo_nombre}</dd></>}
        {!r.lineas && <><dt>Glosa</dt><dd className="glosa">{r.glosa || r.concepto_nombre}</dd></>}
        {r.respaldo && <><dt>Respaldo</dt><dd>{r.respaldo}</dd></>}
      </dl>
      <table className="eg-doc-monto">
        <caption className="sr">Importes del recibo</caption>
        <tbody>
          {r.lineas?.map((l) => (
            <tr key={l.concepto_codigo}><th scope="row">{cantidadCorta(l.cantidad)} × {l.concepto_nombre}, a Bs {formatearMonto(aCentavos(l.precio))}</th><td>{formatearMonto(aCentavos(l.importe))}</td></tr>
          ))}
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
