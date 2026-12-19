"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { parsearMonto } from "@/lib/dinero";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";

// Precio nuevo (solo Contabilidad). Si la cuenta del concepto reparte entre fondos, el reparto se escribe aquí y tiene que sumar el precio:
// la base guarda precio y reparto juntos o ninguno de los dos.
export function FormPrecio({ accion, concepto, precioInicial, hoy, fondos, repartoInicial, pideConfirmar }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; precioInicial: string; hoy: string;
  fondos: FondoOpcion[] | null; repartoInicial: Record<string, string>; pideConfirmar: boolean;
}) {
  const [precio, setPrecio] = useState(precioInicial);
  const [rep, setRep] = useState(repartoInicial);
  const objetivo = parsearMonto(precio);
  const bloquear = !!fondos && (objetivo === null || objetivo <= 0 || !cuadra(rep, objetivo));
  return (
    <FormAccion accion={accion} boton="Guardar precio" deshabilitado={bloquear}>
      <input type="hidden" name="concepto" value={concepto} />
      <Campo id="precio" name="precio" etiqueta="Precio (Bs)" inputMode="decimal" required value={precio} onChange={(e) => setPrecio(e.target.value)} />
      <Campo id="desde-precio" name="desde" type="date" etiqueta="Rige desde" required defaultValue={hoy} ayuda="Puede ser una fecha futura." />
      {pideConfirmar && (
        <div className="field cfg-confirma"><label><input type="checkbox" name="confirmo" value="si" /> Confirmo el cambio de precio</label>
          <span className="hint">Este concepto es de precio estable.</span><ErrorCampo name="confirmo" /></div>
      )}
      {fondos && <div className="frm-todo"><Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo && objetivo > 0 ? objetivo : null} /></div>}
    </FormAccion>
  );
}
