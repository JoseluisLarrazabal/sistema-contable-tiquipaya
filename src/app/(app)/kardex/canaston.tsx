"use client";

import { useId, useRef, useState } from "react";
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
