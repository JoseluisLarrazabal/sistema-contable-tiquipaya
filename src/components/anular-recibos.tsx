"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { moneda } from "@/lib/arqueo";
import { anularRecibos, recibosAnulables, type Anulado, type Destino, type ReciboAnulable } from "@/lib/acciones-anulacion";
import { marcasIniciales, yaAnulado } from "@/lib/anulacion";

const fecha = (f: string) => f.split("-").reverse().join("/");
const detalle = (r: ReciboAnulable) => [r.concepto, r.semana != null ? `semana ${r.semana}` : null].filter(Boolean).join(" · ");

// Ventana para anular uno o varios recibos del mismo cobro. La usan /cobrar, /egresos y /caja.
// La base decide quién puede anular qué; aquí solo se muestra y se pide el motivo.
export function AnularRecibos({ destino, alCerrar, alAnular }: { destino: Destino | null; alCerrar: () => void; alAnular?: (anulados: string[]) => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  const abierto = destino !== null;
  const hizo = useRef<string[] | null>(null); // ids anulados en esta apertura; null = nada cambió
  const ocupadoRef = useRef(false); // hay una petición en curso: no se puede cerrar
  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (abierto && !d.open) d.showModal();
    if (!abierto && d.open) d.close();
  }, [abierto]);
  // La pantalla se refresca al cerrar, no al anular: así la confirmación no desaparece bajo el diálogo.
  function cerrado() {
    // Chrome cierra con la segunda Esc aunque se cancele la primera: con la petición en curso se vuelve a abrir, sin soltar el contenido.
    if (ocupadoRef.current) { ref.current?.showModal(); return; }
    alCerrar();
    if (!hizo.current) return;
    const ids = hizo.current;
    hizo.current = null;
    alAnular?.(ids);
    // Si el botón que abrió el diálogo ya no existe (el recibo quedó anulado), el foco vuelve al contenido y no se pierde en BODY.
    setTimeout(() => { if (!document.activeElement || document.activeElement === document.body || !document.activeElement.isConnected) document.getElementById("main")?.focus(); }, 300);
  }
  return (
    <dialog ref={ref} className="dlg-anular" onClose={cerrado} aria-labelledby="anu-t"
      onCancel={(e) => { if (ocupadoRef.current) e.preventDefault(); }} onKeyDown={(e) => { if (e.key === "Escape" && ocupadoRef.current) e.preventDefault(); }}>
      {/* key: cada vez que se abre sobre otro recibo, el contenido empieza de cero */}
      {destino && <Contenido key={JSON.stringify(destino)} destino={destino} alCerrar={alCerrar} alHecho={(ids) => { hizo.current = [...(hizo.current ?? []), ...ids]; }} ocupadoRef={ocupadoRef} />}
    </dialog>
  );
}

function Contenido({ destino, alCerrar, alHecho, ocupadoRef }: { destino: Destino; alCerrar: () => void; alHecho: (ids: string[]) => void; ocupadoRef: React.RefObject<boolean> }) {
  const [recibos, setRecibos] = useState<ReciboAnulable[] | null>(null);
  const [marcados, setMarcados] = useState<Set<string>>(new Set());
  const [motivo, setMotivo] = useState("");
  const [error, setError] = useState("");
  const [hecho, setHecho] = useState<Anulado[] | null>(null);
  const [pendiente, empezar] = useTransition();
  const idMotivo = useId();
  const motivoRef = useRef<HTMLTextAreaElement>(null);

  useEffect(() => {
    ocupadoRef.current = pendiente;
    return () => { ocupadoRef.current = false; };
  }, [pendiente, ocupadoRef]);

  // Depende del id (un valor primitivo): el padre crea `destino` en cada render y no debe volver a marcar lo que la persona desmarcó.
  const esOperacion = "operacion" in destino;
  const id = "operacion" in destino ? destino.operacion : destino.grupo;
  useEffect(() => {
    let vigente = true;
    const d: Destino = esOperacion ? { operacion: id } : { grupo: id };
    recibosAnulables(d)
      .then((r) => {
        if (!vigente) return;
        if (!r.ok) { setError(r.error); setRecibos([]); return; }
        setRecibos(r.recibos);
        setMarcados(marcasIniciales(d, r.recibos));
      })
      .catch((e) => { unstable_rethrow(e); if (vigente) { setError("No hay conexión con el servidor. Cierra e intenta de nuevo."); setRecibos([]); } });
    return () => { vigente = false; };
  }, [esOperacion, id]);

  const anulables = (recibos ?? []).filter((r) => r.anulable);
  const total = (recibos ?? []).filter((r) => marcados.has(r.operacion_id)).reduce((s, r) => s + aCentavos(Number(r.total)), 0);
  const mon = moneda((recibos ?? [])[0]?.moneda ?? "BOB");
  // Anular solo el ahorro se permite, pero así no se corrige su importe: el ahorro ya no se registra sin la hoja.
  const ahorroSinHoja = (recibos ?? []).some((r) => r.serie === "AH" && marcados.has(r.operacion_id)) && (recibos ?? []).some((r) => r.serie !== "AH" && !r.anulado && !marcados.has(r.operacion_id));

  function confirmar() {
    if (marcados.size === 0) { setError("Marca al menos un recibo."); return; }
    if (motivo.trim().length < 3) { setError("Escribe el motivo de la anulación (al menos 3 letras)."); motivoRef.current?.focus(); return; }
    setError("");
    empezar(async () => {
      try {
        const r = await anularRecibos([...marcados], motivo);
        if (r.ok) { setHecho(r.anulados); alHecho(r.anulados.map((a) => a.operacion_id)); }
        else { setError(r.error); if (yaAnulado(r.error)) alHecho([]); } // otra pantalla ya la anuló: al cerrar se refresca la lista
      } catch (e) {
        unstable_rethrow(e);
        setError("No hay conexión con el servidor. Intenta de nuevo; si ya se anuló, lo verás en la lista.");
        alHecho([]); // pudo anularse sin que llegara la respuesta: al cerrar se refresca la lista
      }
    });
  }

  if (hecho) {
    return (
      <div className="dlg-cuerpo">
        <div className="ok-band"><Icono nombre="check" /><h2 id="anu-t">{hecho.length === 1 ? "Recibo anulado" : `${hecho.length} recibos anulados`}</h2></div>
        <ul className="anu-lista">
          {hecho.map((a) => <li key={a.operacion_id}><b className="num">{a.recibo}</b> anulado con <span className="num">{a.anulacion_recibo}</span></li>)}
        </ul>
        <p className="hint">Los recibos originales siguen guardados. Si hay que registrarlo de nuevo, hazlo como siempre y después indica cuál es el correcto en «Cajas y arqueo», «Correcciones».</p>
        <div className="dlg-botones"><button type="button" className="btn btn-primary" autoFocus onClick={alCerrar}>Cerrar</button></div>
      </div>
    );
  }
  return (
    <form className="dlg-cuerpo" onSubmit={(e) => { e.preventDefault(); confirmar(); }} aria-busy={pendiente}>
      <h2 id="anu-t" className="sec">Anular recibos</h2>
      <p className="hint">El recibo original no se borra: queda guardado, marcado ANULADO, con quién lo anuló y el motivo. Se crea una anulación con la fecha de hoy (la de un movimiento del banco lleva su misma fecha) y la caja vuelve a su saldo anterior. Para corregir, anula y registra de nuevo.</p>
      {recibos === null ? <p className="hint" role="status">Cargando…</p> : (
        <fieldset className="anu-recibos" disabled={pendiente}>
          <legend className="sr">Recibos que se anulan</legend>
          {recibos.map((r) => (
            <label key={r.operacion_id} className={r.anulable ? "anu-fila" : "anu-fila anu-no"}>
              <input type="checkbox" disabled={!r.anulable} checked={marcados.has(r.operacion_id)}
                onChange={(e) => setMarcados((m) => { const n = new Set(m); if (e.target.checked) n.add(r.operacion_id); else n.delete(r.operacion_id); return n; })} />
              <span className="anu-txt"><b className="num">{r.recibo}</b> <span className="hint">{detalle(r)}</span>
                <span className="hint">{fecha(r.fecha)} {r.hora}{r.usuario ? ` · ${r.usuario}` : ""}</span>
                {r.motivo_no && <span className="hint-alerta">{r.motivo_no}</span>}</span>
              <span className="num">{moneda(r.moneda)} {formatearMonto(aCentavos(Number(r.total)))}</span>
            </label>
          ))}
          <div role="status">
            {ahorroSinHoja ? <p className="hint-alerta">Para corregir el importe, anula también la hoja y cobra todo de nuevo.</p>
              : recibos.length > 1 && anulables.length > 1 && <p className="hint">Marca solo lo que se equivocó; los demás recibos del cobro siguen vigentes.</p>}
          </div>
        </fieldset>
      )}
      <div className="field">
        <label htmlFor={idMotivo}>Motivo de la anulación</label>
        <textarea id={idMotivo} ref={motivoRef} className="input anu-motivo" rows={2} maxLength={300} autoComplete="off" value={motivo} onChange={(e) => setMotivo(e.target.value)}
          placeholder="Ej.: se cobró la semana equivocada" disabled={pendiente} aria-describedby={`${idMotivo}-h`} />
        <span id={`${idMotivo}-h`} className="hint">Queda escrito en el Libro Diario y no se borra: no pongas datos de salud ni familiares.</span>
      </div>
      <p role="alert" className="err" tabIndex={-1}>{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>
      <div className="dlg-botones">
        <button type="button" className="btn" onClick={alCerrar} disabled={pendiente}>Volver</button>
        <button type="submit" className="btn btn-primary" disabled={pendiente || marcados.size === 0}>
          {pendiente ? <><Icono nombre="loader-circle" className="spin" />Anulando…</> : `Anular ${marcados.size === 1 ? "1 recibo" : `${marcados.size} recibos`} · ${mon} ${formatearMonto(total)}`}
        </button>
      </div>
    </form>
  );
}
