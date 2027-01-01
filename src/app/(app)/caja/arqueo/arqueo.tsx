"use client";

import { useEffect, useMemo, useRef, useState, useTransition } from "react";
import { flushSync } from "react-dom";
import Link from "next/link";
import { unstable_rethrow, useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { ArqueoImpreso } from "@/components/arqueo-impreso";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { armarCortes, conteoObsoleto, ETIQUETA_ESTADO, moneda, montoMoneda, notaAjuste, parsearCantidad, SIN_CANTIDADES, textoDiferencia, totalContado, contadoEnCero } from "@/lib/arqueo";
import { avisoPosterior, rutaArqueo } from "@/lib/cierre";
import { registrarAjuste } from "../cierre/acciones";
import { FormAjuste } from "../cierre/form-ajuste";
import { cerrarConteo, detalleConteo, guardarConteo, type Conteo, type Respuesta } from "./acciones";
import { imprimirComo } from "@/lib/imprimir";

export type Datos = { caja: { id: string; codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD" }; cortes: number[]; esperado: number | string; cortes_usd: number[] | null; pendiente: Conteo | null; ultimo: Conteo | null; hoy: string; dia: string; atrasados: string[]; precierre: string | null; cerrada?: boolean; precierre_ajeno?: boolean; posterior: number | string | null; pide_motivo: boolean; por_ajustar?: PorAjustar | null };
type PorAjustar = { conteo_id: string; dia: string; diferencia: number | string; razon: string | null }; // del último arqueo cerrado; solo para quien ajusta
export type Historial = { conteo_id: string; fecha: string; hora: string; usuario: string | null; contado: number | string; esperado: number | string; diferencia: number | string; estado: "cerrado" | "pendiente" | "recontado"; justificacion: string | null; motivo: string | null };

const fecha = (f: string) => f.split("-").reverse().join("/");
const cents = (v: number | string) => aCentavos(Number(v));
const nombreCorte = (c: number, mon: string) => `${moneda(mon)} ${formatearMonto(aCentavos(c))}`;

export function Arqueo({ usuario, soloLectura, veCierre, aux, ajusta, datos, historial }: { usuario: string; soloLectura: boolean; veCierre: boolean; aux: boolean; ajusta: boolean; datos: Datos; historial: Historial[] }) {
  const mon = datos.caja.moneda;
  const [conteo, setConteo] = useState<Conteo | null>(datos.pendiente); // conteo guardado en pantalla (pendiente, o el que se acaba de cerrar)
  // Una sola lista de casillas: primero los cortes de la moneda de la caja y, si la caja cuenta dólares aparte, los de dólar.
  const cortesUsd = datos.cortes_usd ?? [];
  const nCaja = datos.cortes.length;
  const atrasado = datos.dia < datos.hoy; // se está terminando un día que quedó sin cerrar
  const sePuedeContar = !!datos.precierre; // sin precierre no hay arqueo (CTO, 31-dic); la base lo exige
  const cierre = aux ? "Cerrar mis cajas" : "Cierre del día";
  const puedePrecerrar = veCierre && !datos.precierre_ajeno; // la caja del delegado la precierra Contabilidad
  const casillas = nCaja + cortesUsd.length;
  const [cant, setCant] = useState<string[]>(() => Array<string>(casillas).fill(""));
  const [justificar, setJustificar] = useState(false);
  const [just, setJust] = useState("");
  const [error, setError] = useState("");
  const [preguntaCero, setPreguntaCero] = useState(false); // se contó cero: se confirma antes de guardar
  const preguntaRef = useRef<HTMLDivElement>(null);
  const [motivo, setMotivo] = useState("");
  const [exigido, setExigido] = useState(false); // la base pidió el motivo aunque esta pantalla no lo sabía
  const pideMotivo = datos.pide_motivo || exigido;
  const motivoRef = useRef<HTMLInputElement>(null);
  // Pestaña vieja: si la base ya tiene otro conteo pendiente (se recontó en otra pantalla), se muestra ese.
  const [visto, setVisto] = useState({ id: datos.pendiente?.conteo_id ?? null, dia: datos.dia });
  const vigente = datos.pendiente?.conteo_id ?? null;
  if (vigente !== visto.id || datos.dia !== visto.dia) {
    setVisto({ id: vigente, dia: datos.dia });
    if (datos.pendiente) { setConteo(datos.pendiente); setJustificar(false); setJust(""); }
    // Cambió la fecha con la pantalla abierta: el conteo del día anterior queda en su aviso; las casillas y el error no se tocan.
    else if (datos.dia !== visto.dia) { setConteo(null); setJustificar(false); setJust(""); }
    else if (conteoObsoleto(conteo, vigente)) { setConteo(null); setJustificar(false); setJust(""); setError("Otra persona ya cerró este conteo. Mira «Arqueos anteriores»; si hace falta, cuenta de nuevo."); }
  }
  const [paraImprimir, setParaImprimir] = useState<Conteo | null>(null);
  const [pendiente, empezar] = useTransition();
  const [imprimiendo, setImprimiendo] = useState(false);
  const clave = useRef<string>(crypto.randomUUID()); // una por conteo pretendido: se renueva si cambia lo contado
  const guardado = `arqueo:${usuario}:${datos.caja.id}:${datos.dia}`; // solo las cantidades, por usuario, caja y día: sobreviven a recargar o a cambiar de caja
  const refs = useRef<(HTMLInputElement | null)[]>([]);
  const guardarRef = useRef<HTMLButtonElement>(null);
  const resultadoRef = useRef<HTMLHeadingElement>(null);
  const ir = useRouter();

  const total = useMemo(() => totalContado(datos.cortes, cant), [datos.cortes, cant]);
  const totalUsd = totalContado(cortesUsd, cant.slice(nCaja));
  const resta = cents(datos.esperado) - total;
  const malas = cant.map((t) => parsearCantidad(t) === null);
  const hayMalas = malas.some(Boolean);

  useEffect(() => {
    if (datos.pendiente) return;
    try {
      const g = JSON.parse(sessionStorage.getItem(guardado) ?? "null");
      if (Array.isArray(g) && g.length === casillas && g.every((x) => typeof x === "string" && /^\d{0,7}$/.test(x))) setCant(g); // eslint-disable-line react-hooks/set-state-in-effect
    } catch { /* sin almacenamiento o dato dañado: se empieza de cero */ }
  }, [guardado]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { if (preguntaCero) preguntaRef.current?.focus(); }, [preguntaCero]);

  // El foco va al resultado cuando se guarda o se cierra.
  useEffect(() => { if (conteo) resultadoRef.current?.focus(); }, [conteo?.conteo_id, conteo?.estado]); // eslint-disable-line react-hooks/exhaustive-deps

  const olvidar = () => { try { sessionStorage.removeItem(guardado); } catch { /* sin almacenamiento */ } };
  const aplicar = (r: Respuesta, despues?: () => void) => {
    if (r.ok) { setConteo(r.conteo); setError(""); setMotivo(""); despues?.(); ir.refresh(); } else { setError(r.error); if (r.pideMotivo) setExigido(true); ir.refresh(); } // refresca: quizá otra pantalla ya cambió el conteo vigente
  };
  const conRed = (f: () => Promise<void>) => empezar(async () => {
    try { await f(); } catch (e) { unstable_rethrow(e); setError("No hay conexión con el servidor. Lo contado se conserva; intenta de nuevo."); }
  });

  function cambiar(i: number, v: string) {
    const nuevo = cant.map((x, j) => (j === i ? v : x));
    setCant(nuevo);
    setPreguntaCero(false);
    try { if (nuevo.every((x) => x === "")) sessionStorage.removeItem(guardado); else sessionStorage.setItem(guardado, JSON.stringify(nuevo)); } catch { /* sin almacenamiento */ }
    clave.current = crypto.randomUUID();
  }
  function teclear(e: React.KeyboardEvent<HTMLInputElement>, i: number) {
    if (e.key !== "Enter") return;
    e.preventDefault(); // Enter baja al siguiente corte; en el último, al botón de guardar
    if (i + 1 < casillas) refs.current[i + 1]?.focus();
    else guardarRef.current?.focus();
  }
  const guardar = (vacia = false) => {
    setPreguntaCero(false);
    if (cant.every((x) => x.trim() === "")) { setError(SIN_CANTIDADES); refs.current[0]?.focus(); return; }
    if (hayMalas) { setError("Hay una cantidad que no es un número entero. Revisa los campos marcados."); refs.current[malas.indexOf(true)]?.focus(); return; }
    if (pideMotivo && motivo.trim().length < 3) { setError("Esta caja ya se contó: escribe el motivo del nuevo conteo (al menos 3 letras)."); motivoRef.current?.focus(); return; }
    // Siempre, sin mirar el saldo: el de esta pantalla puede ser viejo.
    if (!vacia && contadoEnCero(total, totalUsd)) { setError(""); setPreguntaCero(true); return; }
    conRed(async () => aplicar(await guardarConteo(clave.current, datos.caja.id, armarCortes(datos.cortes, cant), pideMotivo ? motivo : "", armarCortes(cortesUsd, cant.slice(nCaja)), datos.dia), olvidar));
  };
  const cerrar = () => {
    if (!conteo) return;
    if (cents(conteo.diferencia) !== 0 && just.trim() === "") { setError("La caja no cuadra: escribe la justificación para cerrar."); return; }
    conRed(async () => aplicar(await cerrarConteo(conteo.conteo_id, just), () => { setJustificar(false); olvidar(); }));
  };
  // La misma acción del cierre. La clave es una por envío pretendido: si la respuesta se pierde, repetir no registra dos veces.
  const claveAjuste = useRef("");
  const ajustar = (motivo: string, respaldo: string) => {
    if (!conteo) return;
    const id = conteo.conteo_id;
    claveAjuste.current ||= crypto.randomUUID();
    setError("");
    conRed(async () => {
      const r = await registrarAjuste(claveAjuste.current, id, motivo, respaldo);
      if (r.definitiva) claveAjuste.current = "";
      if (r.error) { setError(r.error); return; }
      const c = await detalleConteo(id);
      if (c.ok) setConteo(c.conteo); else setError(c.error);
      resultadoRef.current?.focus(); // el formulario desaparece: el foco no se pierde
      ir.refresh();
    });
  };
  function recontar() {
    setConteo(null); setCant(Array<string>(casillas).fill("")); setJustificar(false); setJust(""); setError(""); clave.current = crypto.randomUUID();
    olvidar(); // lo escrito en un reconteo abandonado no debe reaparecer en otro arqueo
    setTimeout(() => refs.current[0]?.focus(), 0);
  }
  async function imprimir(id: string, ya?: Conteo) {
    if (imprimiendo) return;
    setImprimiendo(true); setError("");
    try {
      const c = ya ?? (await detalleConteo(id).then((r) => (r.ok ? r.conteo : (setError(r.error), null))));
      if (!c) return;
      flushSync(() => setParaImprimir(c));
      window.addEventListener("afterprint", () => setParaImprimir(null), { once: true });
      await imprimirComo("documento");
    } catch (e) {
      unstable_rethrow(e);
      setParaImprimir(null); setError("No se pudo preparar la impresión. Vuelve a intentarlo.");
    } finally { setImprimiendo(false); }
  }

  const u = datos.ultimo;
  const porAjustar = datos.por_ajustar;
  const tabla = (cortes: number[], desde: number, m: string, rotulo: string) => (
    <table className="tbl arq-tabla">
      <thead><tr><th scope="col">{rotulo}</th><th scope="col" className="num">Cantidad</th><th scope="col" className="num">Subtotal</th></tr></thead>
      <tbody>
        {cortes.map((c, j) => { const i = desde + j; return (
          <tr key={c}>
            <th scope="row"><label htmlFor={`c-${i}`}>{nombreCorte(c, m)}</label></th>
            <td className="num"><input id={`c-${i}`} ref={(el) => { refs.current[i] = el; }} className="input num arq-cant" type="text" inputMode="numeric" pattern="[0-9]*" autoComplete="off"
              value={cant[i]} placeholder="0" aria-invalid={malas[i] || undefined} onChange={(e) => cambiar(i, e.target.value)} onKeyDown={(e) => teclear(e, i)} onFocus={(e) => e.currentTarget.select()} disabled={pendiente} /></td>
            <td className="num">{formatearMonto((parsearCantidad(cant[i]) ?? 0) * aCentavos(c))}</td>
          </tr>
        ); })}
      </tbody>
    </table>
  );
  return (
    <div className={soloLectura ? "arq arq-lectura" : "arq"}>
      {!soloLectura && <div className="arq-izq">
        {atrasado ? (
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>Estás terminando el día {fecha(datos.dia)}, que quedó sin cerrar.{!datos.precierre && " Para contar de nuevo, vuelve a hoy."}</span>
            <Link href={rutaArqueo(datos.caja.id)} className="btn">Volver a hoy</Link></p>
        ) : datos.atrasados.map((d) => (
          <p key={d} className="warn" role="note"><Icono nombre="triangle-alert" /><span>El día {fecha(d)} quedó sin cerrar.</span>
            <Link href={rutaArqueo(datos.caja.id, d)} className="btn">Terminar el {fecha(d).slice(0, 5)}</Link></p>
        ))}
        {porAjustar && !porAjustar.razon && porAjustar.conteo_id !== conteo?.conteo_id && (
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>El arqueo del {fecha(porAjustar.dia)} quedó sin ajustar. {textoDiferencia(cents(porAjustar.diferencia), mon)}: se registra en <Link href="/caja/cierre" className="enlace">Cierre del día</Link>.</span></p>
        )}
        <div className="sec-head"><h2 id="arq-cont" className="sec">{conteo ? "Conteo guardado" : sePuedeContar ? `Contar ${datos.caja.nombre}` : datos.caja.nombre}</h2>
          {u && !conteo && <span className="hint">Último arqueo cerrado: {fecha(u.fecha)} {u.hora}</span>}</div>
        {!conteo && !sePuedeContar && !atrasado && (
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>
            {datos.cerrada ? "Esta caja ya quedó cerrada hoy: se vuelve a contar con el precierre de un día siguiente."
              : !puedePrecerrar ? "Sin precierre no hay arqueo. Contabilidad hace el precierre del día; cuando esté, aquí se cuenta."
              : `Sin precierre no hay arqueo. Haz primero el precierre ${aux ? "de tus cajas" : "del día"}; después se cuenta aquí.`}
          </span>
            {puedePrecerrar && <Link href="/caja/cierre" className="btn btn-primary">Ir a «{cierre}»</Link>}</p>
        )}
        {datos.precierre && (
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>El día {fecha(datos.precierre)} está en precierre: se cuenta contra el saldo de ese día.{veCierre && <> Con el arqueo cerrado, sigue en <Link href="/caja/cierre" className="enlace">Cierre del día</Link>.</>}</span></p>
        )}
        {datos.precierre && avisoPosterior(datos.posterior, mon, datos.precierre) && (
          <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>{avisoPosterior(datos.posterior, mon, datos.precierre)}</span></p>
        )}
        {conteo ? (
          <Resultado c={conteo} porAjustar={ajusta && porAjustar?.conteo_id === conteo.conteo_id ? porAjustar : null} alAjustar={ajustar} recontable={sePuedeContar} mon={conteo.moneda} justificar={justificar} just={just} setJust={setJust} pendiente={pendiente} imprimiendo={imprimiendo}
            resultadoRef={resultadoRef} alRecontar={recontar} alCerrar={() => (cents(conteo.diferencia) === 0 ? cerrar() : justificar ? cerrar() : setJustificar(true))}
            alImprimir={() => void imprimir(conteo.conteo_id, conteo)} />
        ) : !sePuedeContar ? (
          atrasado && <p className="hint">No queda nada por cerrar del {fecha(datos.dia)} en esta caja.</p>
        ) : (
          <form className="panel arq-form" aria-labelledby="arq-cont" aria-busy={pendiente} onSubmit={(e) => { e.preventDefault(); guardar(); }}>
            <div className="panel-body">
              <p className="hint">Cuenta billetes y monedas de {moneda(mon) === "Bs" ? "bolivianos" : "dólares"} y escribe cuántos hay de cada corte. <kbd>Enter</kbd> pasa al siguiente. Al guardar se compara con el saldo de ese momento.</p>
              {tabla(datos.cortes, 0, mon, "Corte")}
              <div className="arq-total"><span>Total contado</span><output aria-live="polite" className="num">{montoMoneda(total, mon)}</output></div>
              <dl className="lines">
                <dt>Esperado en caja</dt><dd>{montoMoneda(cents(datos.esperado), mon)}</dd>
                <dt>Diferencia</dt><dd><output aria-live="polite">{textoDiferencia(-resta, mon)}</output></dd>
              </dl>
              {cortesUsd.length > 0 && (
                <>
                  <h3 className="arq-cap">Billetes en dólares</h3>
                  <p className="hint">Solo informativos: no entran en el saldo en bolivianos, en la diferencia ni en el asiento.</p>
                  {tabla(cortesUsd, nCaja, "USD", "Corte")}
                  <dl className="lines">
                    <dt>Total en dólares</dt><dd><output aria-live="polite">{montoMoneda(totalUsd, "USD")}</output></dd>
                  </dl>
                </>
              )}
              {pideMotivo && (
                <div className="field"><label htmlFor="arq-motivo">Motivo del nuevo conteo</label>
                  <input ref={motivoRef} id="arq-motivo" className="input" maxLength={300} autoComplete="off" value={motivo} disabled={pendiente}
                    onChange={(e) => { setMotivo(e.target.value); clave.current = crypto.randomUUID(); }} placeholder="Ej.: faltó contar un fajo" /></div>
              )}
              <p role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>
              {preguntaCero && (
                <div ref={preguntaRef} tabIndex={-1} className="warn eg-dup" role="alert">
                  <Icono nombre="triangle-alert" />
                  <span>Contaste {montoMoneda(0, mon)}. ¿La caja de verdad está vacía?</span>
                  <button type="button" className="btn" disabled={pendiente} onClick={() => guardar(true)}>Sí, la caja está vacía: guardar</button>
                  <button type="button" className="enlace" onClick={() => { setPreguntaCero(false); refs.current[0]?.focus(); }}>Volver a contar</button>
                </div>
              )}
              <button ref={guardarRef} type="submit" className="btn btn-primary btn-big" disabled={pendiente || preguntaCero}>
                {pendiente ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : "Guardar conteo"}</button>
            </div>
          </form>
        )}
        {(conteo || !sePuedeContar) && <p role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>}
      </div>}

      <div className="arq-der">
        <div className="sec-head"><h2 id="arq-hist" className="sec">Arqueos anteriores</h2></div>
        <div className="recent" tabIndex={0} role="region" aria-label="Arqueos anteriores de la caja">
          <table className="tbl tbl-envuelve apilada" aria-labelledby="arq-hist">
            <thead><tr><th scope="col">Fecha</th><th scope="col">Usuario</th><th scope="col" className="num">Contado</th><th scope="col">Resultado</th><th scope="col">Estado</th><th scope="col"><span className="sr">Imprimir</span></th></tr></thead>
            <tbody>
              {historial.length === 0 ? <tr><td colSpan={6} className="vacio">Esta caja todavía no tiene conteos.</td></tr>
                : historial.map((h) => (
                  <tr key={h.conteo_id} className={h.estado === "recontado" ? "void" : undefined}>
                    <td data-rotulo="Fecha">{fecha(h.fecha)} <span className="num nw">{h.hora}</span></td>
                    <td data-rotulo="Usuario">{h.usuario}</td>
                    <td className="num" data-rotulo="Contado">{formatearMonto(cents(h.contado))}</td>
                    <td className={cents(h.diferencia) === 0 ? "" : "dif-mal"} data-rotulo="Resultado">{textoDiferencia(cents(h.diferencia), mon).replace(/(Bs|USD) /, "$1\u00a0")}</td>
                    <td title={h.motivo ?? undefined} data-rotulo="Estado">{ETIQUETA_ESTADO[h.estado]}{h.motivo && <small className="hint">{h.motivo}</small>}</td>
                    <td><button type="button" className="enlace" disabled={imprimiendo} aria-label={`Imprimir el conteo del ${fecha(h.fecha)} ${h.hora}`} onClick={() => void imprimir(h.conteo_id)}>Imprimir</button></td>
                  </tr>
                ))}
            </tbody>
          </table>
        </div>
      </div>
      {paraImprimir && <ArqueoImpreso arqueos={[paraImprimir]} />}
    </div>
  );
}

function Resultado({ c, porAjustar, recontable, alAjustar, mon, justificar, just, setJust, pendiente, imprimiendo, resultadoRef, alRecontar, alCerrar, alImprimir }: {
  c: Conteo; porAjustar: PorAjustar | null; recontable: boolean; alAjustar: (motivo: string, respaldo: string) => void; mon: string; justificar: boolean; just: string; setJust: (s: string) => void; pendiente: boolean; imprimiendo: boolean;
  resultadoRef: React.RefObject<HTMLHeadingElement | null>; alRecontar: () => void; alCerrar: () => void; alImprimir: () => void;
}) {
  const dif = cents(c.diferencia);
  const cerrado = c.estado === "cerrado";
  return (
    <div className="panel arq-res-panel">
      <div className={dif === 0 ? "ok-band" : "ok-band arq-mal"}>
        <Icono nombre={dif === 0 ? "check" : "triangle-alert"} />
        <h2 ref={resultadoRef} tabIndex={-1}>{textoDiferencia(dif, mon)}</h2>
      </div>
      <div className="panel-body">
        <dl className="lines">
          <dt>Contado</dt><dd>{montoMoneda(cents(c.contado), mon)}</dd>
          <dt>Esperado en caja</dt><dd>{montoMoneda(cents(c.esperado), mon)}</dd>
          <dt>Saldo del arqueo anterior</dt><dd>{montoMoneda(cents(c.saldo_inicial), mon)}</dd>
          {c.dia && <><dt>Día que se cierra</dt><dd>{fecha(c.dia)}</dd></>}
        </dl>
        {Number(c.contado_usd) > 0 && (
          <div>
            <h3 className="arq-cap">Dólares contados</h3>
            <dl className="lines">
              <dt>Total en dólares</dt><dd>{montoMoneda(cents(c.contado_usd), "USD")}</dd>
            </dl>
            <p className="hint">Solo informativos: no entran en el saldo en bolivianos, en la diferencia ni en el asiento.</p>
          </div>
        )}
        {c.motivo && <p className="hint">Motivo del nuevo conteo: {c.motivo}</p>}
        <div className="recent" tabIndex={0} role="region" aria-label="Movido por cada usuario desde el arqueo anterior">
          <table className="tbl tbl-envuelve">
            <caption className="arq-cap">Movido desde el arqueo anterior</caption>
            <thead><tr><th scope="col">Usuario</th><th scope="col" className="num">Entró</th><th scope="col" className="num">Salió</th></tr></thead>
            <tbody>
              {c.usuarios.length === 0 && !c.anteriores ? <tr><td colSpan={3} className="vacio">Nadie registró movimientos en esta caja.</td></tr>
                : c.usuarios.map((x, i) => <tr key={i}><td className="cut" title={x.usuario}>{x.usuario}</td><td className="num">{formatearMonto(cents(x.entradas))}</td><td className="num">{formatearMonto(cents(x.salidas))}</td></tr>)}
              {c.anteriores && <tr><th scope="row">De días anteriores, sin arqueo cerrado</th><td className="num">{formatearMonto(cents(c.anteriores.entradas))}</td><td className="num">{formatearMonto(cents(c.anteriores.salidas))}</td></tr>}
            </tbody>
          </table>
        </div>
        {c.anulaciones.length > 0 && (
          <div>
            <h3 className="arq-cap">Anulaciones que afectan esta caja</h3>
            <ul className="arq-anul">
              {c.anulaciones.map((a) => <li key={a.anulacion}><b className="num">{a.recibo}</b> · {formatearMonto(cents(a.importe))} · {a.motivo} <span className="hint">({a.anulacion}, {a.usuario ?? "—"}, {fecha(a.fecha)} {a.hora})</span></li>)}
            </ul>
          </div>
        )}
        {c.ajuste && (
          <p className="hint"><b>{notaAjuste(c.ajuste)[0]}</b>{notaAjuste(c.ajuste)[1]}</p>
        )}
        {cerrado ? (
          <p className="hint"><b>Arqueo cerrado</b> por {c.cierre?.cerrado_por ?? "—"} el {fecha(c.cierre?.fecha ?? c.fecha)} {c.cierre?.hora}.{c.cierre?.justificacion ? ` Justificación: ${c.cierre.justificacion}` : ""}</p>
        ) : justificar && dif !== 0 ? (
          <div className="field"><label htmlFor="arq-just">Justificación de la diferencia</label>
            <textarea id="arq-just" className="input anu-motivo" rows={3} maxLength={500} autoFocus value={just} onChange={(e) => setJust(e.target.value)} disabled={pendiente}
              placeholder="Ej.: billete de Bs 20 dañado, se cambia el lunes" />
            <span className="hint">El sistema no ajusta nada solo: la diferencia queda registrada con tu justificación.</span></div>
        ) : null}
        {porAjustar && cerrado && !c.ajuste && (
          <div>
            <h3 className="arq-cap">Ajuste de la diferencia</h3>
            {porAjustar.razon ? <p className="hint">{porAjustar.razon}</p> : <FormAjuste caja={c.caja_nombre} pendiente={pendiente} alRegistrar={alAjustar} />}
          </div>
        )}
        <div className="arq-acciones">
          {!cerrado && <button type="button" className="btn btn-primary" onClick={alCerrar} disabled={pendiente || (justificar && dif !== 0 && just.trim() === "")}>
            {pendiente ? <><Icono nombre="loader-circle" className="spin" />Cerrando…</> : dif === 0 ? "Cerrar arqueo" : justificar ? "Cerrar con esta diferencia" : "Cerrar con diferencia…"}</button>}
          {recontable && <button type="button" className="btn" onClick={alRecontar} disabled={pendiente}>{cerrado ? "Nuevo conteo" : "Recontar"}</button>}
          <button type="button" className="btn" onClick={alImprimir} disabled={imprimiendo}>{imprimiendo ? "Preparando…" : "Imprimir arqueo"}</button>
        </div>
        {recontable && !cerrado && dif !== 0 && !justificar && <p className="hint">Recontar guarda un conteo nuevo; el anterior queda en el historial.</p>}
      </div>
    </div>
  );
}
