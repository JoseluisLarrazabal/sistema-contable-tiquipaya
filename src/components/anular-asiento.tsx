"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { validarMotivo } from "@/lib/obligaciones-entrada";

export type Asiento = { id: string; numero: number | null; fecha: string }; // con la fecha: los números se repiten cada año

type Anular = (asiento: string, motivo: string) => Promise<{ ok: true } | { ok: false; error: string }>;
// textos: para lo que se anula entero y no es «un asiento» (una carga de saldos).
type Textos = { titulo: string; hecho: string; nota: string; boton: string };
type Propios = { anular: Anular; efecto: string; textos?: Textos }; // la acción de servidor y qué pasa al anular

// Como AnularRecibos, para lo que no tiene recibo (deuda sin efectivo, rendición, condonación, asiento manual): pide el motivo y no se cierra con la
// petición en curso.
export function AnularAsiento({ asiento, alCerrar, alAnular, anular, efecto, textos }: Propios & { asiento: Asiento | null; alCerrar: () => void; alAnular: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  const ocupadoRef = useRef(false);
  const cambio = useRef(false); // pudo anularse: al cerrar se relee la pantalla
  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (asiento && !d.open) d.showModal();
    if (!asiento && d.open) d.close();
  }, [asiento]);
  function cerrado() {
    // Chrome cierra con la segunda Esc aunque se cancele la primera: con la petición en curso se vuelve a abrir.
    if (ocupadoRef.current) { ref.current?.showModal(); return; }
    alCerrar();
    if (!cambio.current) return;
    cambio.current = false;
    alAnular();
    // El botón que abrió el diálogo desaparece: el foco vuelve al contenido y no se pierde en BODY.
    setTimeout(() => { if (!document.activeElement || document.activeElement === document.body || !document.activeElement.isConnected) document.getElementById("main")?.focus(); }, 300);
  }
  return (
    <dialog ref={ref} className="dlg-anular" onClose={cerrado} aria-labelledby="anu-as-t"
      onCancel={(e) => { if (ocupadoRef.current) e.preventDefault(); }} onKeyDown={(e) => { if (e.key === "Escape" && ocupadoRef.current) e.preventDefault(); }}>
      {asiento && <Contenido key={asiento.id} anular={anular} efecto={efecto} textos={textos} asiento={asiento} alCerrar={alCerrar} alCambiar={() => { cambio.current = true; }} ocupadoRef={ocupadoRef} />}
    </dialog>
  );
}

function Contenido({ anular, efecto, textos, asiento, alCerrar, alCambiar, ocupadoRef }: Propios & { asiento: Asiento; alCerrar: () => void; alCambiar: () => void; ocupadoRef: React.RefObject<boolean> }) {
  const [motivo, setMotivo] = useState("");
  const [error, setError] = useState("");
  const [hecho, setHecho] = useState(false);
  const [pendiente, empezar] = useTransition();
  const idMotivo = useId();
  const motivoRef = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    ocupadoRef.current = pendiente;
    return () => { ocupadoRef.current = false; };
  }, [pendiente, ocupadoRef]);

  function confirmar() {
    const v = validarMotivo(motivo);
    if (!v.ok) { setError(v.error); motivoRef.current?.focus(); return; }
    setError("");
    empezar(async () => {
      try {
        const r = await anular(asiento.id, motivo);
        alCambiar(); // también tras un error: otra pantalla pudo anularlo antes
        if (r.ok) setHecho(true);
        else setError(r.error);
      } catch (e) {
        unstable_rethrow(e);
        alCambiar();
        setError("No hay conexión con el servidor. Cierra y revisa antes de repetirlo.");
      }
    });
  }

  const t = textos ?? {
    titulo: `Anular el asiento N.º ${asiento.numero} del ${formatearFecha(asiento.fecha)}`,
    hecho: `Asiento N.º ${asiento.numero} del ${formatearFecha(asiento.fecha)} anulado`,
    nota: "El asiento original no se borra: queda guardado junto con su anulación.",
    boton: "Anular el asiento",
  };
  if (hecho) {
    return (
      <div className="dlg-cuerpo">
        <div className="ok-band"><Icono nombre="check" /><h2 id="anu-as-t">{t.hecho}</h2></div>
        <p className="hint">{t.nota}</p>
        <div className="dlg-botones"><button type="button" className="btn btn-primary" autoFocus onClick={alCerrar}>Cerrar</button></div>
      </div>
    );
  }
  return (
    <form className="dlg-cuerpo" onSubmit={(e) => { e.preventDefault(); confirmar(); }} aria-busy={pendiente}>
      <h2 id="anu-as-t" className="sec">{t.titulo}</h2>
      <p className="hint">{efecto}</p>
      <div className="field">
        <label htmlFor={idMotivo}>Motivo de la anulación</label>
        <textarea id={idMotivo} ref={motivoRef} className="input anu-motivo" rows={2} maxLength={300} autoComplete="off" value={motivo} disabled={pendiente} onChange={(e) => setMotivo(e.target.value)} />
      </div>
      <p role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>
      <div className="dlg-botones">
        <button type="button" className="btn" onClick={alCerrar} disabled={pendiente}>Volver</button>
        <button type="submit" className="btn btn-primary" disabled={pendiente}>{pendiente ? <><Icono nombre="loader-circle" className="spin" />Anulando…</> : t.boton}</button>
      </div>
    </form>
  );
}
