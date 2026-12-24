"use client";

import { useId } from "react";
import { useRouter } from "next/navigation";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { anularExtractoMov } from "./acciones";

// «Anular» de una fila del extracto: al abrirlo pide el motivo y no borra nada, solo marca el movimiento. El aviso va a <AvisoPagina/> porque al
// guardar la fila cambia (aparece marcada como anulada y el botón desaparece).
export function AnularFila({ id, descripcion }: { id: string; descripcion: string }) {
  const idCampo = useId();
  const ir = useRouter();
  return (
    <details>
      <summary className="enlace enlace-peligro" aria-label={`Anular «${descripcion.slice(0, 40)}»`}>Anular</summary>
      <FormAccion accion={anularExtractoMov} boton="Confirmar" secundario aviso alGuardar={() => ir.refresh()}>
        <input type="hidden" name="mov" value={id} />
        <Campo id={idCampo} name="motivo" etiqueta="Motivo de la anulación" required maxLength={200} ayuda="No se borra: queda marcado como anulado." />
      </FormAccion>
    </details>
  );
}
