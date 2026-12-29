"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { flushSync } from "react-dom";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { ArqueoImpreso } from "@/components/arqueo-impreso";
import { FechaTexto } from "@/components/fecha-texto";
import { imprimirComo } from "@/lib/imprimir";
import { detallesConteos, type Conteo } from "../arqueo/acciones";
import { montoMoneda, textoDiferencia } from "@/lib/arqueo";
import { arqueosDelDia, avisoPosterior, avisoReapertura, avisoSinContar, avisosDePase, centavos, dma, glosaPase, pasan, pasesDe, pasoCaja, pendientesDeCierre, puedeQuedar, sinDiaMisCajas, sinDiaPorPrecerrar, tarjetaAjustada, type CajaCierre, type CierreHecho, type DiferenciaCierre, type EstadoCierre } from "@/lib/cierre";
import { autorizarAjuste, cambiarFechaPase, cerrarDia, hacerPrecierre, leerCierre, registrarAjuste, reabrirDia, type RespuestaCierre } from "./acciones";

const PASO = { sin_contar: "Falta contar", sin_cerrar: "Falta cerrar el arqueo", listo: "Contada y cerrada", no_requiere: "No hace falta contarla" };
const SIN_RED = "No se pudo confirmar si se guardó (se cortó la conexión). Vuelve a intentarlo: no se registra dos veces.";
const GIRANDO = <><Icono nombre="loader-circle" className="spin" />Guardando…</>;

type Enviar = (que: string, f: (clave: string) => Promise<RespuestaCierre>, exito: string, despues?: () => void) => void;

export function Cierre({ usuario, soloLectura, inicial }: { usuario: string; soloLectura: boolean; inicial: EstadoCierre }) {
  const [e, setE] = useState(inicial);
  const [error, setError] = useState("");
  const [hecho, setHecho] = useState("");
  const [fecha, setFecha] = useState("");
  const [confirmaPre, setConfirmaPre] = useState(""); // el día cuyo precierre se está confirmando
  const [pendiente, empezar] = useTransition();
  const aviso = useRef<HTMLDivElement>(null);
  const claves = useRef<Record<string, string>>({}); // respaldo si no hay sessionStorage

  useEffect(() => { if (error || hecho) aviso.current?.focus(); }, [error, hecho]);
  // Volver a la pestaña (se contó en otra pantalla) relee sin recargar ni perder lo escrito.
  useEffect(() => {
    const releer = () => { if (document.visibilityState === "visible") leerCierre().then((r) => { if (r.estado) setE(r.estado); }, () => {}); };
    releer(); // «atrás» puede traer una versión guardada de la página
    document.addEventListener("visibilitychange", releer);
    return () => document.removeEventListener("visibilitychange", releer);
  }, []);
  // Con el día ya en precierre esa clave cumplió, aunque la respuesta se perdiera: tras reabrir, repetirlo es un envío nuevo.
  const enPrecierre = e.precierre?.fecha;
  useEffect(() => { if (enPrecierre) olvidar(`precierre:${enPrecierre}`); });

  // Una clave por envío pretendido: sobrevive a recargar la pestaña, así repetir tras un corte no registra dos veces.
  const llaveDe = (que: string) => `cierre:${usuario}:${que}`;
  function clave(que: string) {
    const llave = llaveDe(que);
    try {
      const c = sessionStorage.getItem(llave) ?? claves.current[llave] ?? crypto.randomUUID();
      sessionStorage.setItem(llave, c);
      return c;
    } catch {
      return (claves.current[llave] ??= crypto.randomUUID());
    }
  }
  function olvidar(que: string) {
    delete claves.current[llaveDe(que)];
    try { sessionStorage.removeItem(llaveDe(que)); } catch { /* sin almacenamiento */ }
  }

  const enviar: Enviar = (que, f, exito, despues) => {
    setError(""); setHecho("");
    empezar(async () => {
      try {
        const r = await f(clave(que));
        if (r.definitiva) olvidar(que);
        if (r.estado) setE(r.estado);
        if (r.error) setError(r.error);
        else { setHecho(exito); despues?.(); }
      } catch (x) {
        unstable_rethrow(x);
        setError(SIN_RED);
      }
    });
  };

  const aux = e.alcance === "parcial"; // la auxiliar: solo sus cajas
  const parciales = e.parciales ?? [];
  const p = e.precierre;
  // Vienen de la más nueva a la más vieja: se propone el día pendiente más antiguo.
  const cerrado = !p && (e.fechas.length === 0 || e.ultimo_cierre?.fecha === e.hoy); // ya no hay pase por hacer
  const dia = p ? p.fecha : (fecha && e.fechas.includes(fecha) ? fecha : e.fechas.at(-1) ?? e.hoy);
  // El día de la caja de una diferencia: el del precierre de quien la usa, si está en uno.
  const posteriorDe = (d: DiferenciaCierre) => {
    const de = parciales.find((x) => x.cajas.some((c) => c.caja_id === d.caja_id));
    const caja = (de?.cajas ?? e.cajas).find((c) => c.caja_id === d.caja_id);
    const hasta = de?.fecha ?? p?.fecha;
    return hasta ? avisoPosterior(caja?.posterior, d.moneda, hasta) : null;
  };
  const cerrar = (titulo: string, que: Que, x: { id: string; fecha: string }, cajas: CajaCierre[], manana: string) => (
    <Cerrar key={x.id} titulo={titulo} que={que} p={x} cajas={cajas} manana={manana} soloLectura={soloLectura} pendiente={pendiente} enviar={enviar} />
  );

  return (
    <>
      <div ref={aviso} tabIndex={-1} className="cie-aviso">
        <p role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>
        <p role="status" className="okmsg">{hecho && <><Icono nombre="check" /><span>{hecho}</span></>}</p>
      </div>

      {e.sin_cerrar_desde && (
        <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>Hay días sin cerrar desde el {dma(e.sin_cerrar_desde)}: su plata sigue en las cajas y entra en el siguiente cierre.</span></p>
      )}

      {aux && e.general && !p && <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>Contabilidad tiene en precierre el día {dma(e.general)}: con esa fecha o anterior no entran cobros. Puedes hacer el precierre de tus cajas igual: salen del suyo.</span></p>}

      <div className="caja">
        <h2 className="sec">{p ? `En precierre: día ${dma(p.fecha)}` : "1. Precierre"}</h2>
        {p ? (
          <>
            <p>Lo hizo {p.usuario ?? "—"} el {p.hora}. No entran operaciones {aux ? "en tus cajas " : ""}con fecha {dma(p.fecha)} ni anterior; las de días siguientes siguen entrando.</p>
            {!soloLectura && <Reabrir id={p.id} titulo={aux ? "Reabrir mi precierre" : "Reabrir el día"}
              exito={aux ? avisoReapertura("tus cajas", p.fecha, e.barrera) : "El día se reabrió: vuelven a entrar operaciones."} pendiente={pendiente} enviar={enviar} />}
          </>
        ) : e.sin_caja ? (
          <p className="hint">No tienes una caja asignada. Pídela a Contabilidad en Configuración, Cajas.</p>
        ) : e.bloqueo ? (
          <p className="hint">{e.bloqueo}</p>
        ) : e.fechas.length === 0 ? (
          <p className="hint">{aux ? sinDiaMisCajas(e.pase_pendiente) : sinDiaPorPrecerrar(e)}</p>
        ) : soloLectura ? <p className="hint">No hay ningún día en precierre.</p> : (
          <form className="frm" onSubmit={(x) => { x.preventDefault(); setConfirmaPre(dia); }}>
            <p className="hint">{aux ? "Desde el precierre no entran operaciones en tus cajas con esa fecha ni anteriores. Después las cuentas y las cierras."
              : "Desde el precierre no entran operaciones con esa fecha ni anteriores. Después se cuentan las cajas y se cierra."}</p>
            {e.pase_pendiente && <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>No entra en el precierre de hoy: {e.pase_pendiente.cajas}. Su pase ya salió con fecha {dma(e.pase_pendiente.fecha)}; lo que cobres ahí entra en el cierre de ese día.</span></p>}
            {e.fechas.length > 1 && (
              <div className="field"><label htmlFor="cie-fecha">Día a cerrar</label>
                <select id="cie-fecha" className="input" value={dia} onChange={(x) => setFecha(x.target.value)}>
                  {e.fechas.map((f) => <option key={f} value={f}>{dma(f)}{f === e.hoy ? " (hoy)" : " (último día con movimientos)"}</option>)}
                </select></div>
            )}
            {confirmaPre === dia ? (
              <div className="warn eg-dup cie-confirma" role="alert">
                <Icono nombre="triangle-alert" />
                <span>{aux ? <>¿Hacer el precierre de tus cajas del {dma(dia)}? No se podrá cobrar, pagar ni anular en ellas con esa fecha ni anteriores. Puedes reabrirlo mientras no las cierres.</>
                  : <>¿Hacer el precierre del {dma(dia)}? Nadie podrá cobrar, pagar ni anular con fecha {dia === e.hoy ? "de hoy" : `${dma(dia)} ni anterior`}; solo Contabilidad lo reabre.</>}</span>
                <button type="button" className="btn btn-primary" disabled={pendiente}
                  onClick={() => enviar(`precierre:${dia}`, (c) => hacerPrecierre(c, dia), `Precierre del ${dma(dia)} hecho. Ahora cuenta las cajas.`, () => setConfirmaPre(""))}>{pendiente ? GIRANDO : "Sí, hacer el precierre"}</button>
                <button type="button" className="btn" disabled={pendiente} autoFocus onClick={() => setConfirmaPre("")}>Todavía no</button>
              </div>
            ) : <div className="frm-pie"><button type="submit" className="btn btn-primary" disabled={pendiente}>Hacer precierre del {dma(dia)}…</button></div>}
          </form>
        )}
        {(e.fuera ?? []).length > 0 && <p className="hint">Fuera del cierre general, porque las cierra quien las usa: {e.fuera!.join(", ")}.</p>}
      </div>

      <h2 className="sec" id="cie-cajas">{p ? "2. Contar las cajas" : aux ? "Mis cajas" : "Cajas"}</h2>
      {e.cajas.length === 0 ? <p className="hint">{aux ? "No tienes cajas para cerrar." : "No hay cajas de efectivo configuradas."}</p> : (
        <Tarjetas etiqueta="cie-cajas" cajas={e.cajas} hasta={p?.fecha} cerrado={cerrado} soloLectura={soloLectura} diferencias={e.diferencias} />
      )}

      {p && <ImprimirArqueos {...arqueosDelDia(e.cajas)} />}

      {e.diferencias.length > 0 && (
        <>
          <h2 className="sec">Diferencias sin regularizar</h2>
          {e.diferencias.map((d) => <Diferencia key={d.conteo_id} d={d} soloLectura={soloLectura} autoriza={e.autoriza_ajustes} pendiente={pendiente} enviar={enviar}
            posterior={posteriorDe(d)} />)}
        </>
      )}

      {p && cerrar(`3. ${soloLectura ? "Cierre pendiente del día" : aux ? "Cerrar mis cajas del" : "Cerrar el día"} ${dma(p.fecha)}`, aux ? "mis cajas" : "el día", p, e.cajas, e.manana)}

      {parciales.map((x) => (
        <section key={x.id} className="cie-parcial" aria-labelledby={`pa-${x.id}`}>
          <div className="caja">
            <h2 className="sec" id={`pa-${x.id}`}>Cajas de {x.usuario ?? "—"}: en precierre del {dma(x.fecha)}</h2>
            <p>Lo hizo el {x.hora}. Las puede cerrar quien las usa, o Contabilidad desde aquí.</p>
            {!soloLectura && <Reabrir id={x.id} titulo={`Reabrir el precierre de ${x.usuario ?? "—"}`} exito={avisoReapertura("esas cajas", x.fecha, e.barrera)} pendiente={pendiente} enviar={enviar} />}
          </div>
          <Tarjetas etiqueta={`pa-${x.id}`} cajas={x.cajas} hasta={x.fecha} cerrado={false} soloLectura={soloLectura} diferencias={e.diferencias} />
          <ImprimirArqueos {...arqueosDelDia(x.cajas)} dia={x.fecha} />
          {cerrar(`Cerrar las cajas de ${x.usuario ?? "—"} del ${dma(x.fecha)}`, "sus cajas", x, x.cajas, x.manana)}
        </section>
      ))}

      {(e.cierres_parciales ?? []).map((c) => <Hecho key={`${c.fecha}-${c.usuario}-${c.hora}`} titulo={`Cierre de ${c.usuario ?? "—"}: ${dma(c.fecha)}`} c={c}
        mover={!soloLectura} pendiente={pendiente} enviar={enviar} />)}

      {e.ultimo_cierre && <Hecho titulo={`${aux ? "Mi último cierre" : "Último cierre"}: ${dma(e.ultimo_cierre.fecha)}`} c={e.ultimo_cierre}
        mover={!soloLectura && !aux} pendiente={pendiente} enviar={enviar} />}
    </>
  );
}

function Tarjetas({ etiqueta, cajas, hasta, cerrado, soloLectura, diferencias }: {
  etiqueta: string; cajas: CajaCierre[]; hasta?: string; cerrado: boolean; soloLectura: boolean; diferencias: DiferenciaCierre[]; // hasta: el día en precierre
}) {
  return (
    <ul className="cajas cie-cajas" aria-labelledby={etiqueta}>
      {cajas.map((c) => {
        const paso = pasoCaja(c);
        const ajustada = tarjetaAjustada(c, diferencias);
        const sinContar = hasta && avisoSinContar(c);
        return (
          <li key={c.caja_id} className="caja-card">
            <span className="caja-nom">{c.nombre}<small>{c.codigo} · {c.moneda === "USD" ? "dólares" : "bolivianos"}</small></span>
            <dl className="lines">
              <dt>{hasta ? "Según libros" : "Saldo de hoy"}</dt><dd>{montoMoneda(centavos(c.saldo), c.moneda)}</dd>
              {hasta && c.sirve && <><dt>Contado</dt><dd>{montoMoneda(centavos(c.contado ?? 0), c.moneda)}</dd>
                <dt>Resultado</dt>{ajustada
                  ? <dd className={ajustada === "Regularizado" ? undefined : "dif-mal"}>{ajustada}</dd>
                  : <dd className={centavos(c.diferencia ?? 0) === 0 ? undefined : "dif-mal"}>{textoDiferencia(centavos(c.diferencia ?? 0), c.moneda)}</dd>}</>}
              {!cerrado && <><dt>Pasa a</dt><dd className="cie-banco">{c.destino_nombre ?? "Se queda en la caja"}</dd></>}
            </dl>
            {hasta && paso !== "listo" && avisoPosterior(c.posterior, c.moneda, hasta) && <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>{avisoPosterior(c.posterior, c.moneda, hasta)}</span></p>}
            {sinContar ? <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>{sinContar}</span></p>
              : hasta && <p className={`cie-paso${paso === "listo" ? " okmsg" : ""}`}><Icono nombre={paso === "listo" ? "check" : "circle-alert"} />{PASO[paso]}</p>}
            {!soloLectura && hasta && paso !== "listo" && <Link href={`/caja/arqueo?caja=${c.caja_id}`} className="btn">{paso === "sin_cerrar" ? "Cerrar arqueo" : "Contar"}<span className="sr"> de {c.nombre}</span></Link>}
          </li>
        );
      })}
    </ul>
  );
}

function Reabrir({ id, titulo, exito, pendiente, enviar }: { id: string; titulo: string; exito: string; pendiente: boolean; enviar: Enviar }) {
  const [motivo, setMotivo] = useState("");
  return (
    <details className="acc">
      <summary>{titulo}</summary>
      <form className="frm" onSubmit={(x) => { x.preventDefault(); enviar(`reabrir:${id}`, (c) => reabrirDia(c, id, motivo), exito, () => setMotivo("")); }}>
        <div className="field"><label htmlFor={`cie-motivo-${id}`}>Motivo de la reapertura</label>
          <input id={`cie-motivo-${id}`} className="input" required minLength={3} maxLength={300} value={motivo} onChange={(x) => setMotivo(x.target.value)} autoComplete="off" />
          <span className="hint">Los conteos hechos en este precierre dejan de servir.</span></div>
        <div className="frm-pie"><button type="submit" className="btn" disabled={pendiente}>{pendiente ? GIRANDO : titulo}</button></div>
      </form>
    </details>
  );
}

// El paso 3: qué pasa a cada banco y el botón de cerrar. Vale para el general y para las cajas de una persona.
type Que = "el día" | "mis cajas" | "sus cajas";
const CIERRE: Record<Que, (dia: string) => { pregunta: string; hecho: string }> = {
  "el día": (d) => ({ pregunta: `Un día cerrado no se reabre. ¿Cerrar el ${d} con los pases de arriba?`, hecho: `Día ${d} cerrado.` }),
  "mis cajas": (d) => ({ pregunta: `Lo cerrado no se reabre. ¿Cerrar tus cajas del ${d} con los pases de arriba?`, hecho: `Tus cajas del ${d} quedaron cerradas.` }),
  "sus cajas": (d) => ({ pregunta: `Lo cerrado no se reabre. ¿Cerrar esas cajas del ${d} con los pases de arriba?`, hecho: `Cajas del ${d} cerradas.` }),
};
function Cerrar({ titulo, que, p, cajas, manana, soloLectura, pendiente, enviar }: {
  titulo: string; que: Que; p: { id: string; fecha: string }; cajas: CajaCierre[]; manana: string; soloLectura: boolean; pendiente: boolean; enviar: Enviar;
}) {
  const texto = CIERRE[que](dma(p.fecha));
  const [confirmando, setConfirmando] = useState(false);
  const [glosas, setGlosas] = useState<Record<string, string>>({});
  const [quedan, setQuedan] = useState<Record<string, boolean>>({}); // cajas de ahorro que hoy no pasan al banco
  const faltan = pendientesDeCierre(cajas);
  const conEleccion = cajas.map((c) => (puedeQuedar(c) && quedan[c.caja_id] ? { ...c, importe: 0 } : c));
  const pases = avisosDePase(conEleccion, manana);
  const glosaDe = (caja: string) => glosas[caja] ?? glosaPase(p.fecha);

  return (
    <div className="caja">
      <h2 className="sec">{titulo}</h2>
      {pases.length > 0 && <ul className="cie-pases">{pases.map((t) => <li key={t}>{t}</li>)}</ul>}
      {pases.length === 0 && faltan.length === 0 && <p className="hint">No hay efectivo que pasar a banco.</p>}
      {faltan.length > 0 && <p className="hint">Cuánto pasa a cada banco se ve con las cajas contadas y sus arqueos cerrados.</p>}
      {faltan.length > 0 && <ul className="cie-faltan">{faltan.map((t) => <li key={t}><Icono nombre="circle-alert" />{t}</li>)}</ul>}
      {cajas.map((c) => avisoSinContar(c) && <p key={c.caja_id} className="warn" role="note"><Icono nombre="triangle-alert" /><span>{c.nombre}. {avisoSinContar(c)}.</span></p>)}
      {!soloLectura && faltan.length === 0 && cajas.filter(puedeQuedar).map((c) => (
        <label key={c.caja_id} className="cie-queda"><input type="checkbox" checked={!quedan[c.caja_id]} disabled={pendiente}
          onChange={(x) => { setConfirmando(false); setQuedan({ ...quedan, [c.caja_id]: !x.target.checked }); }} />
          <span>Pasar {c.nombre} a {c.destino_nombre}. Quítalo si vas a devolver ahorro antes del {dma(manana)}: el dinero se queda en la caja.</span></label>
      ))}
      {!soloLectura && faltan.length === 0 && pasan(conEleccion).map((c) => (
        <div key={c.caja_id} className="field cie-glosa"><label htmlFor={`gl-${c.caja_id}`}>Glosa del asiento: {c.nombre} a {c.destino_nombre}</label>
          <input id={`gl-${c.caja_id}`} className="input" maxLength={150} value={glosaDe(c.caja_id)} disabled={pendiente} autoComplete="off"
            onChange={(x) => { setConfirmando(false); setGlosas({ ...glosas, [c.caja_id]: x.target.value }); }} /></div>
      ))}
      {!soloLectura && faltan.length === 0 && pasan(conEleccion).length > 0 && <p className="hint">Puedes cambiar cada glosa antes de cerrar. El asiento agrega las cajas y el número de comprobante. Si la dejas vacía, queda la propuesta.</p>}
      {soloLectura ? null : confirmando && faltan.length === 0 ? (
        <div className="warn eg-dup cie-confirma" role="alert">
          <Icono nombre="triangle-alert" />
          <span>{texto.pregunta}</span>
          <button type="button" className="btn btn-primary" disabled={pendiente}
            onClick={() => enviar(`cerrar:${p.id}`, (c) => cerrarDia(c, p.id, pasesDe(conEleccion, manana, glosaDe)), texto.hecho, () => setConfirmando(false))}>{pendiente ? GIRANDO : `Sí, cerrar ${que}`}</button>
          <button type="button" className="btn" disabled={pendiente} autoFocus onClick={() => setConfirmando(false)}>Todavía no</button>
        </div>
      ) : (
        <div className="frm-pie"><button type="button" className="btn btn-primary" disabled={pendiente || faltan.length > 0} onClick={() => setConfirmando(true)}>Cerrar {que}…</button></div>
      )}
    </div>
  );
}

// Un cierre ya hecho: sus pases y sus arqueos. `mover`: quien puede cambiar la fecha de un pase y anota la boleta.
function Hecho({ titulo, c, mover, pendiente, enviar }: { titulo: string; c: CierreHecho; mover: boolean; pendiente: boolean; enviar: Enviar }) {
  return (
    <div className="caja">
      <h2 className="sec">{titulo}</h2>
      <p className="hint">Lo cerró {c.usuario ?? "—"} el {c.hora}.{c.cajas?.length ? ` Cajas: ${c.cajas.join(", ")}.` : ""}</p>
      {c.pases.length === 0 ? <p>No pasó efectivo a banco.</p> : (
        <ul className="cie-pases">
          {c.pases.map((x) => (
            <li key={x.recibo}><b className="num">{x.recibo}</b> · {montoMoneda(centavos(x.importe), x.moneda)} de {x.caja} a {x.banco}, con fecha {dma(x.fecha)}
              {x.anulado && <span className="tag-void">Anulado</span>}
              {x.antes && <span className="hint"> Antes con fecha {dma(x.antes)}. Motivo del cambio: {x.motivo}</span>}
              {mover && !x.anulado && x.sugerida && <MoverPase key={x.id} pase={{ ...x, sugerida: x.sugerida }} desde={c.fecha} pendiente={pendiente} enviar={enviar} />}</li>
          ))}
        </ul>
      )}
      <ImprimirArqueos arqueos={c.arqueos ?? []} faltan={(c.sin_arqueo ?? []).map((n) => `${n} (sin arqueo cerrado)`)} dia={c.fecha} />
      {mover && c.pases.length > 0 && <p className="hint">Cuando lo deposites, anota el número de la boleta en <Link href="/caja/banco">Movimientos del banco</Link>.</p>}
    </div>
  );
}

// Todos los arqueos cerrados del día en un solo trabajo (el navegador lo guarda como PDF). Con `dia`, los del último cierre.
function ImprimirArqueos({ arqueos, faltan, dia }: { arqueos: string[]; faltan: string[]; dia?: string }) {
  const [para, setPara] = useState<Conteo[] | null>(null);
  const [preparando, setPreparando] = useState(false);
  const [error, setError] = useState("");

  async function imprimir() {
    setPreparando(true); setError("");
    try {
      const r = await detallesConteos(arqueos);
      if (!r.ok) { setError(r.error); return; }
      flushSync(() => setPara(r.conteos));
      window.addEventListener("afterprint", () => setPara(null), { once: true });
      await imprimirComo("documento");
    } catch (x) {
      unstable_rethrow(x);
      setPara(null); setError("No se pudo preparar la impresión. Vuelve a intentarlo.");
    } finally { setPreparando(false); }
  }

  return (
    <div className="cie-imprimir">
      {arqueos.length > 0 && <button type="button" className="btn" disabled={preparando} onClick={() => void imprimir()}>
        <Icono nombre={preparando ? "loader-circle" : "printer"} className={preparando ? "spin" : undefined} />
        {preparando ? "Preparando…" : "Imprimir los arqueos del día"}{dia && <span className="sr"> {dma(dia)}</span>}
      </button>}
      {faltan.length > 0 && <p className="hint">{arqueos.length > 0 ? "No salen" : "Todavía no hay arqueos cerrados para imprimir"}: {faltan.join(", ")}.</p>}
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />{error}</p>}
      {para && <ArqueoImpreso arqueos={para} />}
    </div>
  );
}

function MoverPase({ pase, desde, pendiente, enviar }: {
  pase: { id: string; recibo: string; sugerida: string }; desde: string; pendiente: boolean;
  enviar: Enviar;
}) {
  const [fecha, setFecha] = useState(pase.sugerida);
  const [motivo, setMotivo] = useState("");
  return (
    <details className="acc">
      <summary>Cambiar la fecha<span className="sr"> del pase {pase.recibo}</span></summary>
      <form className="frm" onSubmit={(x) => { x.preventDefault(); enviar(`pase:${pase.id}`, () => cambiarFechaPase(pase.id, fecha, motivo), `El pase queda con fecha ${dma(fecha)}.`); }}>
        <p className="hint">Para cuando ese día no se pudo depositar. El pase {pase.recibo} se anula y se registra otro igual con la nueva fecha; mientras tanto el dinero figura en la caja y no se puede hacer otro precierre hasta esa fecha.</p>
        <div className="field"><label htmlFor={`mv-f-${pase.id}`}>Nueva fecha</label>
          <FechaTexto id={`mv-f-${pase.id}`} className="input" required min={desde} value={fecha} onChange={(x) => setFecha(x.target.value)} /></div>
        <div className="field"><label htmlFor={`mv-m-${pase.id}`}>Motivo</label>
          <input id={`mv-m-${pase.id}`} className="input" required minLength={3} maxLength={300} value={motivo} onChange={(x) => setMotivo(x.target.value)} autoComplete="off" /></div>
        <div className="frm-pie"><button type="submit" className="btn btn-primary" disabled={pendiente}>Cambiar la fecha</button></div>
      </form>
    </details>
  );
}

function Diferencia({ d, soloLectura, autoriza, posterior, pendiente, enviar }: {
  d: DiferenciaCierre; soloLectura: boolean; autoriza: boolean; posterior: string | null; pendiente: boolean;
  enviar: Enviar;
}) {
  const [motivo, setMotivo] = useState("");
  const [respaldo, setRespaldo] = useState("");
  const texto = textoDiferencia(centavos(d.diferencia), d.moneda);
  const a = d.ajuste;
  return (
    <div className="caja">
      <p><b>{d.caja_nombre}:</b> <span className={centavos(d.diferencia) === 0 ? undefined : "dif-mal"}>{texto}</span> <span className="hint">(conteo del {dma(d.fecha)}{d.dia && d.dia !== d.fecha ? `, cierre del ${dma(d.dia)}` : ""})</span></p>
      {posterior && <p className="warn" role="note"><Icono nombre="triangle-alert" /><span>{posterior}</span></p>}
      {a ? (
        <>
          <dl className="lines cie-ajuste">
            <dt>Motivo</dt><dd>{a.motivo}</dd>
            <dt>Respaldo</dt><dd>{a.respaldo}</dd>
            <dt>Preparó</dt><dd>{a.preparado_por ?? "—"}</dd>
          </dl>
          {!d.ajustable ? <p className="hint">{d.razon}</p>
            : !autoriza ? <p className="hint">Preparado y sin registrar.</p>
            : <div className="frm-pie"><button type="button" className="btn btn-primary" disabled={pendiente}
                onClick={() => enviar(`autorizar:${a.id}`, () => autorizarAjuste(a.id), `Ajuste de ${d.caja_nombre} registrado.`)}>Registrar el ajuste<span className="sr"> de {d.caja_nombre}</span></button></div>}
        </>
      ) : !d.ajustable ? <p className="hint">{d.razon}</p> : soloLectura || !autoriza ? <p className="hint">Sin ajuste registrado.</p> : (
        <details className="acc">
          <summary>Registrar el ajuste</summary>
          <form className="frm" onSubmit={(x) => { x.preventDefault(); enviar(`ajuste:${d.conteo_id}`, (c) => registrarAjuste(c, d.conteo_id, motivo, respaldo), `Ajuste de ${d.caja_nombre} registrado.`); }}>
            <div className="field"><label htmlFor={`aj-m-${d.conteo_id}`}>Motivo</label>
              <input id={`aj-m-${d.conteo_id}`} className="input" required minLength={3} maxLength={300} value={motivo} onChange={(x) => setMotivo(x.target.value)} autoComplete="off" /></div>
            <div className="field"><label htmlFor={`aj-r-${d.conteo_id}`}>Respaldo (acta, informe o nota)</label>
              <input id={`aj-r-${d.conteo_id}`} className="input" required maxLength={200} value={respaldo} onChange={(x) => setRespaldo(x.target.value)} autoComplete="off" /></div>
            <div className="frm-pie"><button type="submit" className="btn btn-primary" disabled={pendiente}>Registrar el ajuste<span className="sr"> de {d.caja_nombre}</span></button></div>
          </form>
        </details>
      )}
    </div>
  );
}
