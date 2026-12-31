"use client";

import { useEffect, useRef } from "react";
import { FormAccion, ErrorCampo, useCampo } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { SelectorCuenta } from "@/app/(app)/configuracion/conceptos/selector-cuenta";
import { crearConceptoRapido } from "@/app/(app)/configuracion/conceptos/acciones";

// cuentas: las de detalle encendidas, en bolivianos y del tipo de la pantalla (ingreso o gasto).
export type DatosOtro = { cuentas: { codigo: string; nombre: string }[]; fondos: { codigo: string; nombre: string }[] };

// «Otro…» de Otros ingresos y Egresos: el concepto se crea con su cuenta y su fondo, y queda elegido en el formulario.
// Va fuera del <form> de la pantalla: un envío de aquí no puede cobrar.
export function ConceptoOtro({ tipo, conMonto = false, abierto, cuentas, fondos, alCerrar, alCrear }: DatosOtro & {
  tipo: "ingreso" | "egreso";
  conMonto?: boolean; // ofrece «Monto fijo»: solo quien puede poner precios
  abierto: boolean;
  alCerrar: () => void;
  alCrear: (codigo: string, fondo: string) => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current!;
    if (abierto && !d.open) d.showModal();
    if (!abierto && d.open) d.close();
  }, [abierto]);
  return (
    <dialog ref={ref} className="dlg-anular" aria-labelledby="otro-t" onClose={alCerrar}>
      {abierto && (
        <div className="dlg-cuerpo">
          <h2 id="otro-t" className="sec">Concepto nuevo de {tipo}</h2>
          <p className="hint">Queda en Configuración, Conceptos{conMonto ? "" : ", con importe libre"}. Solo lo usan Administración y Contabilidad.</p>
          <FormAccion boton="Crear concepto" accion={async (f) => {
            const r = await crearConceptoRapido(f);
            if (r.valor) { ref.current?.close(); alCrear(r.valor, f.get("fondo") as string); }
            return r;
          }}>
            <input type="hidden" name="naturaleza" value={tipo === "egreso" ? "egreso" : "ingreso_libre"} />
            <Nombre />
            <div className="frm-todo"><SelectorCuenta cuentas={cuentas} etiqueta={tipo === "egreso" ? "Cuenta de gasto" : "Cuenta de ingreso"} /></div>
            <Fondo fondos={fondos} />
            {conMonto && <div className="frm-todo"><Campo id="otro-precio" name="precio" className="input num" inputMode="decimal" etiqueta="Monto fijo (Bs, opcional)" ayuda="Con monto, se cobra siempre ese precio. Vacío: se escribe el importe al cobrar." /></div>}
          </FormAccion>
          <div className="dlg-botones"><button type="button" className="btn" onClick={() => ref.current?.close()}>Volver</button></div>
        </div>
      )}
    </dialog>
  );
}

function Nombre() {
  const { invalido, idError } = useCampo("nombre");
  return (
    <div className="field frm-todo">
      <label htmlFor="otro-nombre">Nombre del concepto</label>
      <input id="otro-nombre" name="nombre" className="input" autoComplete="off" maxLength={80} required aria-invalid={invalido || undefined} aria-describedby={invalido ? idError : undefined} />
      <ErrorCampo name="nombre" />
    </div>
  );
}

function Fondo({ fondos }: { fondos: DatosOtro["fondos"] }) {
  const { invalido, idError } = useCampo("fondo");
  return (
    <div className="field frm-todo">
      <label htmlFor="otro-fondo">Fondo</label>
      <select id="otro-fondo" name="fondo" className="input" defaultValue="" required aria-invalid={invalido || undefined} aria-describedby={invalido ? idError : undefined}>
        <option value="" disabled>Elige el fondo</option>
        {fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
      </select>
      <ErrorCampo name="fondo" />
    </div>
  );
}
