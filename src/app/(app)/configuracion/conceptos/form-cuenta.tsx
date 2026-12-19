"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";
import { SelectorCuenta } from "./selector-cuenta";

type Modo = "ninguno" | "operacion" | "reparto";
const MODOS: [Modo, string][] = [["ninguno", "Sin fondo"], ["operacion", "El fondo se elige en cada operación"], ["reparto", "Repartir entre fondos (importes fijos)"]];

// Regla sencilla: una cuenta, con o sin persona y con o sin fondo. El sentido (Debe/Haber) lo arma el sistema según el tipo de concepto.
export function FormCuenta({ accion, concepto, cuentas, cuentaInicial, personaInicial, modoInicial, repartoInicial, fondos, objetivo, hoy, puedeRepartir }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; cuentas: { codigo: string; nombre: string }[]; cuentaInicial: string | null;
  personaInicial: boolean; modoInicial: Modo; repartoInicial: Record<string, string>; fondos: FondoOpcion[]; objetivo: number | null; hoy: string; puedeRepartir: boolean;
}) {
  const [modo, setModo] = useState<Modo>(modoInicial);
  const [rep, setRep] = useState(repartoInicial);
  return (
    <FormAccion accion={accion} boton="Guardar cuenta" deshabilitado={modo === "reparto" && !cuadra(rep, objetivo)}>
      <input type="hidden" name="concepto" value={concepto} />
      <SelectorCuenta cuentas={cuentas} inicial={cuentaInicial} />
      <Campo id="desde-cuenta" name="desde" type="date" etiqueta="Rige desde" required defaultValue={hoy} ayuda="Si ya hay cobros con la cuenta anterior, elige una fecha posterior." />
      <div className="field cfg-confirma"><label><input type="checkbox" name="persona" value="si" defaultChecked={personaInicial} /> Pedir el socio o persona en el asiento</label></div>
      <fieldset className="field cfg-modos">
        <legend>Fondo</legend>
        {MODOS.filter(([m]) => m !== "reparto" || puedeRepartir).map(([m, t]) => (
          <label key={m}><input type="radio" name="fondo" value={m} checked={modo === m} onChange={() => setModo(m)} /> {t}</label>
        ))}
      </fieldset>
      {modo === "reparto" && <div className="frm-todo"><Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo} /></div>}
    </FormAccion>
  );
}
