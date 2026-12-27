"use client";

import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore } from "react";
import { createPortal } from "react-dom";
import { AJUSTE_CERO, LIMITE_AJUSTE_MM, armarImpresion, camposHR, comprobante, dosDecimales, formatoDe, parsearAjuste, partesFecha, periodoDe, tasaRecibo, ticketDe, ticketDeCobro, type Ajuste, type ReciboCobro, type ReciboImpreso, type Ticket } from "@/lib/impresion";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { montoEnLetras } from "@/lib/letras";

// Papel de los recibos y desplazamiento x/y en mm, por puesto, en localStorage.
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
  const enRollo = (r: ReciboImpreso) => !hoja && (formatoDe(r) === "ing" || (ajuste.papel === "rollo" && formatoDe(r) !== "eg"));
  // Los recibos de cobro salen siempre en rollo térmico de 80 mm, aunque el puesto tenga papel carta.
  const tickets = !hoja && (cobro || ajuste.papel === "rollo" || aparte.some((r) => formatoDe(r) === "ing")) ? [...(cobro ? [ticketDeCobro(cobro)] : []), ...aparte.filter(enRollo).map(ticketDe)] : [];
  const cal = { transform: `translate(${ajuste.x}mm, ${ajuste.y}mm)` };
  return createPortal(
    <div className="print-root" aria-hidden="true">
      {tickets.length > 0 && <Rollo tickets={tickets} ajuste={hoja ? ajuste : { x: 0, y: 0, papel: ajuste.papel }} />}
      {hoja && hojas.map((r, i) => {
        return (
          <section className="pag" key={`${r.operacion_id}-${i}`}>
            <div className="cal" style={cal}>
              <HojaRuta r={r} />
              {r.anulado && <div className={`sello sello-hr`}>ANULADO</div>}
            </div>
          </section>
        );
      })}
      {!hoja && aparte.filter((r) => !enRollo(r)).map((r, i) => {
        const formato = formatoDe(r);
        // Los comprobantes ocupan la carta entera en papel blanco: con el ajuste vertical gastaban otra hoja, en blanco.
        const comprobante = formato === "eg" || formato === "ing";
        return (
          <section className={comprobante ? "pag pag-eg" : "pag"} key={`${r.operacion_id}-${i}`}>
            <div className="cal" style={comprobante ? undefined : cal}>
              {formato === "hr" ? <HojaRuta r={r} /> : formato === "eg" ? <Egreso r={r} /> : formato === "ing" ? <Ingreso r={r} /> : <Ahorro r={r} />}
              {(r.anulado || r.copia) && <div className={`sello sello-${formato === "ing" ? "eg" : formato}`}>{r.anulado ? "ANULADO" : "COPIA"}</div>}
            </div>
          </section>
        );
      })}
    </div>,
    document.body,
  );
}

// El papel es continuo: el alto de cada recibo se mide antes de imprimir y se declara como tamaño de su página, para que el corte salga donde termina.
// Nunca más bajo que ancho: el navegador lo mandaría apaisado y saldría girado.
function Rollo({ tickets, ajuste }: { tickets: Ticket[]; ajuste: Ajuste }) {
  const estilo = useRef<HTMLStyleElement>(null);
  const cuerpo = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const raiz = cuerpo.current?.parentElement;
    if (!raiz || !estilo.current || !cuerpo.current) return;
    const medir = () => {
      raiz.classList.add("midiendo");
      estilo.current!.textContent = [...cuerpo.current!.children]
        .map((t, i) => `@page rollo${i} { size: 80mm ${Math.max(81, Math.ceil((t.getBoundingClientRect().height * 25.4) / 96) + 1)}mm; margin: 0; }`).join("\n");
      raiz.classList.remove("midiendo");
    };
    const imgs = Array.from(cuerpo.current.querySelectorAll("img"));
    const pendientes = imgs.filter((img) => !img.complete);
    if (pendientes.length === 0) {
      medir();
      return;
    }
    let restantes = pendientes.length;
    const uno = () => {
      restantes -= 1;
      if (restantes <= 0) medir();
    };
    pendientes.forEach((img) => {
      img.addEventListener("load", uno, { once: true });
      img.addEventListener("error", uno, { once: true });
    });
  }, [tickets]);
  return (
    <>
      <style ref={estilo} />
      <div ref={cuerpo}>
        {tickets.map((t, i) => <article className="tk" style={{ page: `rollo${i}`, transform: `translate(${ajuste.x}mm, ${ajuste.y}mm)` }} key={t.numero}><TicketRollo t={t} /></article>)}
      </div>
    </>
  );
}

function TicketRollo({ t }: { t: Ticket }) {
  const f = partesFecha(t.fecha);
  return (
    <>
      <div style={{ display: "flex", alignItems: "center", justifyContent: "center", gap: "2mm", marginBottom: "1.5mm" }}>
        <img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ width: "14mm", height: "auto", display: "block" }} />
        <h1 style={{ margin: 0, textAlign: "left" }}>{t.titulo}</h1>
      </div>
      <p className="tk-num">N.º {t.numero}</p>
      <p className="tk-centro">{LUGAR}, {f.dia}/{f.mes}/{f.anio} · {t.hora}</p>
      {t.sello && <p className="tk-sello">{t.sello}</p>}
      <dl>{t.datos.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      <ul>
        {t.lineas.map((l, i) => (
          <li key={i} className={l.anulada ? "tk-anulada" : undefined}>
            <b>{l.nombre}</b>
            {l.detalle && <span>{l.detalle}</span>}
            {l.recibos && <span>N.º {l.recibos}</span>}
            {l.anulada && <b>ANULADO, no suma</b>}
            <span className="tk-monto"><span>{cantidadCorta(l.cantidad)} × {formatearMonto(l.precio)}</span><span className="tk-imp">{formatearMonto(l.importe)}</span></span>
          </li>
        ))}
      </ul>
      <p className="tk-total"><span>TOTAL {t.enDolares ? "USD" : "Bs"}</span><span>{formatearMonto(t.total)}</span></p>
      {t.total > 0 && <p>Son: {letras(t.total / 100, t.enDolares)}</p>}
    </>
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
const simbolo = (r: ReciboImpreso) => (r.moneda === "USD" ? "USD" : "Bs");
const cantidadCorta = (n: number) => (Number.isInteger(n) ? String(n) : String(Number(n.toFixed(4))));
// El render no puede lanzar: la BD ya rechaza los totales fuera de rango antes de registrar la impresión.
const letras = (n: number, enDolares = false) => { try { return montoEnLetras(n, enDolares); } catch { return ""; } };

const LUGAR = "Tiquipaya"; // pendiente: configurable por organización

// Cabecera del RECIBO-COBRO (ahorro y cobro): número, semana y gestión, y el recuadro de lugar, señor, línea y placa.
// El recuadro del número crece: un cobro puede citar varios recibos.
function CabeceraCobro({ r, numero, semana, gestion }: { r: ReciboImpreso; numero: string; semana: number | null | undefined; gestion: number | null | undefined }) {
  const f = partesFecha(r.fecha);
  return (
    <>
      <img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ position: "absolute", left: "66pt", top: "12pt", width: "200pt", height: "auto" }} />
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
  return (
    <>
      <CabeceraCobro r={r} numero={comprobante(r)} semana={r.semana} gestion={r.gestion} />
      <R x={26} y={132} w={556} h={54} />
      <i className="linea-h" style={{ left: "26pt", top: "148pt", width: "556pt" }} />
      {[104, 398, 456, 512].map((x) => <i key={x} className="linea-v" style={{ left: `${x}pt`, top: "132pt", height: "54pt" }} />)}
      <T x={35} y={136}>Codigo</T><T x={126} y={136}>Descripciòn</T><T x={402} y={136}>Canti</T><T x={462} y={136}>P.Unit</T><T x={516} y={136}>Importe {r.moneda === "USD" ? "USD" : "Bs."}</T>
      <T x={30} y={152}>{r.concepto_codigo}</T><T x={108} y={152}>{r.concepto_nombre.toUpperCase()}</T>
      <T x={410} y={152}>{cantidadCorta(r.cantidad)}</T><T x={488} y={152}>{dosDecimales(r.precio)}</T><T x={554} y={152}>{dosDecimales(r.importe)}</T>
      <T x={35} y={198} b>Son:</T><T x={60} y={198} b>{letras(r.total, r.moneda === "USD")}</T>
      {r.tc && <T x={35} y={217}>Tipo de cambio: {tasaRecibo(r)}</T>}
      <R x={424} y={192} w={158} h={40} />
      <i className="linea-h" style={{ left: "424pt", top: "211pt", width: "158pt" }} />
      <T x={428} y={198}>T. PARCIAL</T><T x={560} y={198}>{dosDecimales(r.total)}</T>
      <T x={428} y={217} b>TOTAL</T><T x={558} y={217} b>{dosDecimales(r.total)}</T>
    </>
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

// Las tres firmas de lo que sale en hoja carta (COM-04). Lo que no se conoce queda en blanco, para llenarlo a mano.
function Firmas({ r, interesado }: { r: ReciboImpreso; interesado: string | null | undefined }) {
  return (
    <div className="eg-doc-firmas">
      <div><span>Firma Interesado</span><small>Nombre: {interesado}</small><small>C.I./NIT: {r.documento}</small></div>
      <div><span>Autorizado</span></div>
      <div><span>Responsable</span><small>{r.responsable}</small></div>
    </div>
  );
}

// Comprobante de egreso: hoja carta completa, diseño propio (no hay formulario preimpreso). Flujo normal dentro de la página; importes con coma
// decimal, como la pantalla (HR y AH siguen con punto: copian formularios del sindicato). La devolución de ahorro sale aquí con su número AH.
function Egreso({ r }: { r: ReciboImpreso }) {
  const f = partesFecha(r.fecha);
  const ahorro = r.serie === "AH";
  return (
    <article className="eg-doc">
      <header className="eg-doc-cab">
        <div style={{ display: "flex", alignItems: "center", gap: "12pt" }}>
          <img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ width: "60pt", height: "auto" }} />
          <div>
            <h1>{ahorro ? "Devolución de ahorro" : "Comprobante de egreso"}</h1>
            <p>{LUGAR}, {f.larga} · {r.hora}</p>
          </div>
        </div>
        <p className="eg-doc-num"><span>N.º</span> {comprobante(r)}</p>
      </header>
      <dl className="eg-doc-datos">
        <dt>Tipo</dt><dd>{ahorro ? "Egreso (devolución de ahorro)" : "Egreso"}</dd>
        <dt>{ahorro ? "Se devuelve a" : "Se paga a"}</dt><dd className="fuerte">{r.beneficiario}</dd>
        {!ahorro && <><dt>Concepto</dt><dd>{r.concepto_nombre}</dd></>}
        <dt>Sale de</dt><dd>{r.caja_nombre}</dd>
        {r.tc && <><dt>Tipo de cambio</dt><dd>{tasaRecibo(r)}</dd></>}
        {!ahorro && <><dt>Fondo</dt><dd>{r.fondo_codigo ? `${r.fondo_codigo} · ${r.fondo_nombre}` : "Sin fondo"}</dd></>}
        <dt>Glosa</dt><dd className="glosa">{r.glosa}</dd>
        <dt>Respaldo</dt><dd>{r.respaldo}</dd>
      </dl>
      <table className="eg-doc-monto">
        <caption className="sr">Importes del comprobante</caption>
        <tbody>
          {!!r.retenido && <>
            <tr><th scope="row">Importe que se salda, {simbolo(r)}</th><td>{formatearMonto(aCentavos(r.importe))}</td></tr>
            <tr><th scope="row">Retenido: {r.retenido_por}</th><td>−{formatearMonto(aCentavos(r.retenido))}</td></tr>
          </>}
          <tr className="neto"><th scope="row">Importe entregado, {simbolo(r)}</th><td>{formatearMonto(aCentavos(r.total))}</td></tr>
        </tbody>
      </table>
      <p className="eg-doc-letras"><b>Son:</b> {letras(r.total, r.moneda === "USD")}</p>
      <Firmas r={r} interesado={r.beneficiario} />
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
        <div style={{ display: "flex", alignItems: "center", gap: "12pt" }}>
          <img src="/logo-sindicato.png" alt="Logo del Sindicato" decoding="sync" loading="eager" style={{ width: "60pt", height: "auto" }} />
          <div>
            <h1>Recibo de ingreso</h1>
            <p>{LUGAR}, {f.larga} · {r.hora}</p>
          </div>
        </div>
        <p className="eg-doc-num"><span>N.º</span> {comprobante(r)}</p>
      </header>
      <dl className="eg-doc-datos">
        <dt>Tipo</dt><dd>Ingreso</dd>
        <dt>Recibí de</dt><dd className="fuerte">{pagador || "—"}</dd>
        {r.placa && <><dt>Placa</dt><dd>{r.placa.replace(/^(\d+)([A-Z]+)$/, "$1 $2")}{r.linea ? ` · Línea ${r.linea}` : ""}</dd></>}
        {!r.lineas && <><dt>Concepto</dt><dd>{r.concepto_nombre}</dd>
        <dt>Cantidad</dt><dd>{cantidadCorta(r.cantidad)} × {simbolo(r)} {formatearMonto(aCentavos(r.precio))}</dd></>}
        {periodo && <><dt>Periodo</dt><dd>{periodo}</dd></>}
        <dt>Caja</dt><dd>{r.caja_nombre}</dd>
        {r.tc && <><dt>Tipo de cambio</dt><dd>{tasaRecibo(r)}</dd></>}
        {r.fondo_codigo && <><dt>Fondo</dt><dd>{r.fondo_codigo} · {r.fondo_nombre}</dd></>}
        {!r.lineas && <><dt>Glosa</dt><dd className="glosa">{r.glosa || r.concepto_nombre}</dd></>}
        {r.respaldo && <><dt>Respaldo</dt><dd>{r.respaldo}</dd></>}
      </dl>
      <table className="eg-doc-monto">
        <caption className="sr">Importes del recibo</caption>
        <tbody>
          {r.lineas?.map((l) => (
            <tr key={l.concepto_codigo}><th scope="row">{cantidadCorta(l.cantidad)} × {l.concepto_nombre}, a {simbolo(r)} {formatearMonto(aCentavos(l.precio))}</th><td>{formatearMonto(aCentavos(l.importe))}</td></tr>
          ))}
          <tr className="neto"><th scope="row">Importe recibido, {simbolo(r)}</th><td>{formatearMonto(aCentavos(r.total))}</td></tr>
        </tbody>
      </table>
      <p className="eg-doc-letras"><b>Son:</b> {letras(r.total, r.moneda === "USD")}</p>
      <Firmas r={r} interesado={pagador} />
    </article>
  );
}

// Botón y diálogo juntos: va en cada pantalla que imprime recibos, porque no todos los roles entran a Cobrar.
export function AjustarImpresion() {
  const [ajuste, guardar] = useAjuste();
  const [abierto, setAbierto] = useState(false);
  return (
    <>
      <button type="button" className="enlace" onClick={() => setAbierto(true)}>Ajustar impresión</button>
      <DialogoAjuste key={`${ajuste.x}/${ajuste.y}/${ajuste.papel}/${abierto}`} abierto={abierto} alCerrar={() => setAbierto(false)} ajuste={ajuste} alGuardar={guardar} />
    </>
  );
}

function DialogoAjuste({ abierto, alCerrar, ajuste, alGuardar }: { abierto: boolean; alCerrar: () => void; ajuste: Ajuste; alGuardar: (a: Ajuste) => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  const [x, setX] = useState(String(ajuste.x));
  const [y, setY] = useState(String(ajuste.y));
  const [papel, setPapel] = useState(ajuste.papel);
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
      <form method="dialog" onSubmit={(e) => { e.preventDefault(); if (valido) { alGuardar({ x: nx, y: ny, papel }); alCerrar(); } }}>
        <h2 id="ajuste-t" className="sec">Ajustar impresión</h2>
        <p className="hint">Se guarda en este navegador: cada puesto tiene el suyo.</p>
        <div className="field"><label htmlFor="aj-papel">Papel de los recibos</label>
          <select id="aj-papel" className="input" value={papel} onChange={(e) => setPapel(e.target.value as Ajuste["papel"])} aria-describedby="aj-papel-h">
            <option value="carta">Hoja carta</option><option value="rollo">Rollo de 80 mm</option>
          </select>
          <span id="aj-papel-h" className="hint">En rollo salen los recibos de cobro, ahorro, materiales y otros ingresos. La hoja de ruta, los egresos y los arqueos siguen en hoja.</span></div>
        <p className="hint">Desplaza la hoja de ruta{papel === "carta" && " y los recibos del cobro y del ahorro"}, en milímetros. Positivo: a la derecha y hacia abajo.</p>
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
