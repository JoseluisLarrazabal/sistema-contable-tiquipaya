"use client";

import { Fragment, useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { fechaReal } from "@/lib/fechas";
import { parsearMonto } from "@/lib/dinero";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";

export type ReparteDesde = { desde: string; reparto: Record<string, string> | null };

// Precio nuevo (solo Contabilidad). Si la cuenta que rige en la fecha escrita reparte entre fondos, el reparto se escribe aquí y tiene que sumar
// el precio: la base guarda precio y reparto juntos o ninguno de los dos. Por eso la regla se elige con la fecha, no con lo que rige hoy.
export function FormPrecio({ accion, concepto, precioInicial, hoy, fondos, reglas, pideConfirmar }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; precioInicial: string; hoy: string;
  fondos: FondoOpcion[]; reglas: ReparteDesde[]; pideConfirmar: boolean;
}) {
  // La regla que rige en esa fecha (reglas viene ordenada de la más reciente a la más antigua).
  const reglaEn = (f: string) => reglas.find((r) => r.desde <= f);
  const inicial = reglaEn(hoy)?.reparto ?? {};
  const [precio, setPrecio] = useState(precioInicial);
  const [fecha, setFecha] = useState(hoy);
  const [rep, setRep] = useState(inicial);
  // Cuando la página trae datos nuevos (tras guardar), el formulario vuelve a armarse con ellos.
  const firma = `${precioInicial}|${hoy}|${JSON.stringify(reglas)}`;
  const [vista, setVista] = useState(firma);
  const reiniciar = () => { setPrecio(precioInicial); setFecha(hoy); setRep(inicial); };
  if (vista !== firma) { setVista(firma); reiniciar(); }

  const regla = fechaReal(fecha) ? reglaEn(fecha) : undefined;
  const reparte = !!regla?.reparto;
  const objetivo = parsearMonto(precio);
  const bloquear = reparte && (objetivo === null || objetivo <= 0 || !cuadra(rep, objetivo));
  return (
    <FormAccion accion={accion} boton="Guardar precio" deshabilitado={bloquear} alGuardar={reiniciar}>
      <Fragment key={firma}>
        <input type="hidden" name="concepto" value={concepto} />
        <Campo id="precio" name="precio" etiqueta="Precio (Bs)" inputMode="decimal" required value={precio} onChange={(e) => setPrecio(e.target.value)} />
        <Campo id="desde-precio" name="desde" type="date" etiqueta="Rige desde" required value={fecha} ayuda="Puede ser una fecha futura."
          onChange={(e) => { setFecha(e.target.value); const r = fechaReal(e.target.value) ? reglaEn(e.target.value) : undefined; setRep(r?.reparto ?? {}); }} />
        {pideConfirmar && (
          <div className="field cfg-confirma"><label><input type="checkbox" name="confirmo" value="si" /> Confirmo el cambio de precio</label>
            <span className="hint">Este concepto es de precio estable.</span><ErrorCampo name="confirmo" /></div>
        )}
        {reparte && <div className="frm-todo"><Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo && objetivo > 0 ? objetivo : null} /></div>}
      </Fragment>
    </FormAccion>
  );
}
