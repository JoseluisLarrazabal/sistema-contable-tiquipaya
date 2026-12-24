"use client";

import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { createPortal } from "react-dom";
import { AJUSTE_CERO, LIMITE_AJUSTE_MM, armarImpresion, camposHR, dosDecimales, formatoDe, parsearAjuste, partesFecha, periodoDe, type Ajuste, type ReciboCobro, type ReciboImpreso } from "@/lib/impresion";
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

// Una hoja carta por recibo. Se pinta en el body (portal) y solo se ve al imprimir: la pantalla del cajero queda oculta con @media print.
// Los recibos de un cobro salen juntos en un RECIBO-COBRO; con `hoja`, solo las hojas de ruta (formulario preimpreso, otro papel).
export function RecibosImpresos({ recibos, ajuste, hoja }: { recibos: ReciboImpreso[]; ajuste: Ajuste; hoja?: boolean }) {
  const { cobro, aparte, hojas } = armarImpresion(recibos);
  const cal = { transform: `translate(${ajuste.x}mm, ${ajuste.y}mm)` };
  return createPortal(
    <div className="print-root" aria-hidden="true">
      {!hoja && cobro && (
        <section className="pag pag-rc">
          <div className="cal" style={cal}>
            <Cobro c={cobro} />
            {(cobro.anulado === "total" || cobro.copia) && <div className="sello sello-ah">{cobro.anulado === "total" ? "ANULADO" : "COPIA"}</div>}
          </div>
        </section>
      )}
      {(hoja ? hojas : aparte).map((r, i) => {
        const formato = formatoDe(r);
        // El recibo de ahorro sale como ticket térmico 80x80 (COM-01).
        const ticket = formato === "ah";
        // Los comprobantes ocupan la carta entera en papel blanco: con el ajuste vertical gastaban otra hoja, en blanco.
        const comprobante = formato === "eg" || formato === "ing";
        const clase = ticket ? "pag pag-ticket" : comprobante ? "pag pag-eg" : "pag";
        return (
          <section className={clase} key={`${r.operacion_id}-${i}`}>
            <div className="cal" style={comprobante ? undefined : cal}>
              {formato === "hr" ? <HojaRuta r={r} /> : formato === "eg" ? <Egreso r={r} /> : formato === "ing" ? <Ingreso r={r} /> : <Ahorro r={r} />}
              {(r.anulado || r.copia) && <div className={`sello ${ticket ? "sello-ticket" : `sello-${formato === "ing" ? "eg" : formato}`}`}>{r.anulado ? "ANULADO" : "COPIA"}</div>}
            </div>
          </section>
        );
      })}
    </div>,
    document.body,
  );
}

const T = ({ x, y, s = 8, b, children }: { x: number; y: number; s?: number; b?: boolean; children: React.ReactNode }) => (
  <span className={b ? "t" : "t n"} style={{ left: `${x}pt`, top: `${y}pt`, fontSize: `${s}pt` }}>{children}</span>
);
const R = ({ x, y, w, h }: { x: number; y: number; w: number; h: number }) => <i className="caja" style={{ left: `${x}pt`, top: `${y}pt`, width: `${w}pt`, height: `${h}pt` }} />;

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

// Cabecera del RECIBO-COBRO (ahorro y cobro): número, semana y gestión, y el recuadro de lugar, señor, línea y placa.
// El recuadro del número crece: un cobro puede citar varios recibos.
function CabeceraCobro({ r, numero, semana, gestion }: { r: ReciboImpreso; numero: string; semana: number | null | undefined; gestion: number | null | undefined }) {
  const f = partesFecha(r.fecha);
  return (
    <>
      {/* El logo del Sindicato va en (66, 12), ≈ 200 x 120 pt: configurable más adelante, no está en el repositorio. */}
      <div className="rc-num"><span>RECIBO N°</span><b>{numero}</b></div>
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
  // Ticket térmico de 80 mm x 80 mm (DEC-06 / COM-01).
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

// El recibo de un cobro: el mismo RECIBO-COBRO, con la tabla en flujo porque las líneas y la lista de semanas (hasta 53) empujan el total.
// La línea anulada se marca y no suma; los importes llegan en centavos.
function Cobro({ c }: { c: ReciboCobro }) {
  const total = c.total / 100;
  return (
    <>
      <CabeceraCobro r={c.cabecera} numero={c.numero} semana={c.cabecera.semana_cobro} gestion={c.cabecera.gestion_cobro} />
      <div className="rc-cuerpo">
        <table className="rc-tabla">
          <thead><tr><th>Codigo</th><th>Descripciòn</th><th>Canti</th><th>P.Unit</th><th>Importe Bs.</th></tr></thead>
          <tbody>
            {c.lineas.map((l, i) => (
              <tr key={i} className={l.anulada ? "rc-anulada" : undefined}>
                <td>{l.codigo}</td>
                <td>
                  {l.nombre.toUpperCase()}<br />{l.detalle}
                  {l.recibos && <><br />N.º {l.recibos}</>}
                  {l.anulada && <><br /><b>ANULADO</b></>}
                </td>
                <td className="num">{dosDecimales(l.cantidad)}</td><td className="num">{dosDecimales(l.precio / 100)}</td><td className="num">{dosDecimales(l.importe / 100)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <div className="rc-pie">
          <p>{c.total > 0 && <b>Son: {letras(total)}</b>}</p>
          <dl><dt>T. PARCIAL</dt><dd>{dosDecimales(total)}</dd><dt className="rc-total">TOTAL</dt><dd className="rc-total">{dosDecimales(total)}</dd></dl>
        </div>
      </div>
    </>
  );
}

// Comprobante de egreso: hoja carta completa, diseño propio (no hay formulario preimpreso). Flujo normal dentro de la página; importes en Bs con coma
// decimal, como la pantalla (HR y AH siguen con punto: copian formularios del sindicato). La devolución de ahorro sale aquí con su número AH.
function Egreso({ r }: { r: ReciboImpreso }) {
  const f = partesFecha(r.fecha);
  const ahorro = r.serie === "AH";
  return (
    <article className="eg-doc">
      <header className="eg-doc-cab">
        <div>
          <h1>{ahorro ? "Devolución de ahorro" : "Comprobante de egreso"}</h1>
          <p>{LUGAR}, {f.larga} · {r.hora}</p>
        </div>
        <p className="eg-doc-num"><span>N.º</span> {r.serie} {r.numero_texto}</p>
      </header>
      <dl className="eg-doc-datos">
        <dt>{ahorro ? "Se devuelve a" : "Se paga a"}</dt><dd className="fuerte">{r.beneficiario}</dd>
        {!ahorro && <><dt>Concepto</dt><dd>{r.concepto_nombre}</dd></>}
        <dt>Caja</dt><dd>{r.caja_nombre}</dd>
        {!ahorro && <><dt>Fondo</dt><dd>{r.fondo_codigo ? `${r.fondo_codigo} · ${r.fondo_nombre}` : "Sin fondo"}</dd></>}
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
// Sirve para otros ingresos y reposiciones (sin glosa propia: se imprime el nombre del concepto).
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
        <p className="hint">Desplaza la hoja de ruta y los recibos del cobro y del ahorro en este puesto, en milímetros. Los comprobantes de ingreso y egreso no se mueven. Positivo: a la derecha y hacia abajo. Se guarda en este navegador.</p>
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
