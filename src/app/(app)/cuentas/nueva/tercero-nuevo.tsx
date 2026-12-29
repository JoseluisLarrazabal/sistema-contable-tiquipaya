"use client";

import { useEffect, useRef } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion, useCampo } from "@/components/form-accion";
import { registrarTercero } from "../acciones";

export type Tercero = { id: string; codigo: string; nombre: string };

// Alta de un proveedor o acreedor que todavía no está, sin salir de la deuda. Va fuera de su <form>: guardarlo no registra la deuda.
export function TerceroNuevo({ abierto, alCerrar, alCrear }: { abierto: boolean; alCerrar: () => void; alCrear: (t: Tercero) => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current!;
    if (abierto && !d.open) d.showModal();
    if (!abierto && d.open) d.close();
  }, [abierto]);
  return (
    <dialog ref={ref} className="dlg-anular" aria-labelledby="ter-t" onClose={alCerrar}>
      {abierto && (
        <div className="dlg-cuerpo">
          <h2 id="ter-t" className="sec">Tercero nuevo</h2>
          <p className="hint">Queda en Socios y vehículos, marcado como proveedor.</p>
          <FormAccion boton="Registrar y elegir" accion={async (f) => {
            const r = await registrarTercero(f);
            if (r.valor) { ref.current?.close(); alCrear(JSON.parse(r.valor) as Tercero); }
            return r;
          }}>
            <div className="frm-todo"><Campo id="ter-nombre" name="nombre" etiqueta="Nombre o razón social" maxLength={120} required /></div>
            <Campo id="ter-doc" name="documento" etiqueta="NIT o documento (opcional)" maxLength={30} />
            <Tipo />
          </FormAccion>
          <div className="dlg-botones"><button type="button" className="btn" onClick={() => ref.current?.close()}>Volver</button></div>
        </div>
      )}
    </dialog>
  );
}

function Tipo() {
  const { invalido, idError } = useCampo("tipo");
  return (
    <div className="field">
      <label htmlFor="ter-tipo">Tipo de persona</label>
      <select id="ter-tipo" name="tipo" className="input" defaultValue="" required aria-invalid={invalido || undefined} aria-describedby={invalido ? idError : undefined}>
        <option value="" disabled>Elige</option>
        <option value="natural">Natural</option>
        <option value="juridica">Jurídica (empresa)</option>
      </select>
      <ErrorCampo name="tipo" />
    </div>
  );
}
