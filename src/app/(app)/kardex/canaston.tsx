"use client";

import { useEffect, useId, useRef, useState } from "react";
import { FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";

// Botón que pide confirmación (y los datos que falten) en una ventana antes de ejecutar la acción.
export function BotonDialogo({ etiqueta, rotulo, clase = "btn", titulo, confirmar, accion, children }: {
  etiqueta: string; rotulo?: string; clase?: string; titulo: string; confirmar: string; accion: (f: FormData) => Promise<Estado>; children: React.ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const id = useId();
  const [veces, setVeces] = useState(0); // al cerrar se rearma: cada apertura empieza en blanco sin perder el foco del primer campo
  return (
    <>
      <button type="button" className={clase} aria-label={rotulo} onClick={() => ref.current?.showModal()}>{etiqueta}</button>
      <dialog ref={ref} className="dlg-anular" aria-labelledby={id} onClose={() => setVeces((n) => n + 1)}>
        <div className="dlg-cuerpo" key={veces}>
          <h2 id={id} className="sec">{titulo}</h2>
          <FormAccion accion={accion} boton={confirmar} aviso alGuardar={() => ref.current?.close()}>{children}</FormAccion>
          <div className="dlg-botones"><button type="button" className="btn" onClick={() => ref.current?.close()}>Volver</button></div>
        </div>
      </dialog>
    </>
  );
}

// «Sin pagar / Condonada»: al guardar, el botón pulsado desaparece y el foco se queda en el de la misma semana.
export function GrupoSemana({ estado, etiqueta, children }: { estado: string; etiqueta: string; children: React.ReactNode }) {
  const caja = useRef<HTMLDivElement>(null);
  const tocada = useRef(false);
  useEffect(() => {
    if (!tocada.current) return;
    tocada.current = false;
    caja.current?.querySelector("button")?.focus();
  }, [estado]);
  return <div ref={caja} className="kdx-selector rep-ui" role="group" aria-label={etiqueta} onClickCapture={() => { tocada.current = true; }}>{children}</div>;
}

export function MarcarTodos() {
  return (
    <label className="kdx-marca">
      <input type="checkbox" onChange={(e) => {
        const { checked, form } = e.currentTarget;
        form?.querySelectorAll<HTMLInputElement>('input[name="persona"]').forEach((x) => { x.checked = checked; });
      }} />
      <span className="sr">Marcar todos</span>
    </label>
  );
}
