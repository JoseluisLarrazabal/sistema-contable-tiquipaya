"use client";

import { Fragment, useState } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { fechaReal } from "@/lib/fechas";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";
import { SelectorCuenta } from "./selector-cuenta";

type Modo = "ninguno" | "operacion" | "reparto";
const MODOS: [Modo, string][] = [["ninguno", "Sin fondo"], ["operacion", "El fondo se elige en cada operación"], ["reparto", "Repartir entre fondos (importes fijos)"]];

// Regla sencilla: una cuenta, con o sin persona y con o sin fondo. El sentido (Debe/Haber) lo arma el sistema según el tipo de concepto.
// El reparto debe sumar el precio que rige en la fecha elegida (precios: [{desde, centavos}], del más reciente al más antiguo).
export function FormCuenta({ accion, concepto, cuentas, cuentaInicial, personaInicial, modoInicial, repartoInicial, fondos, precios, hoy, puedeRepartir }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; cuentas: { codigo: string; nombre: string }[]; cuentaInicial: string | null;
  personaInicial: boolean; modoInicial: Modo; repartoInicial: Record<string, string>; fondos: FondoOpcion[];
  precios: { desde: string; centavos: number }[]; hoy: string; puedeRepartir: boolean;
}) {
  const [modo, setModo] = useState<Modo>(modoInicial);
  const [rep, setRep] = useState(repartoInicial);
  const [fecha, setFecha] = useState(hoy);
  // Cuando la página trae datos nuevos (tras guardar), el formulario vuelve a armarse con ellos.
  const firma = `${cuentaInicial}|${personaInicial}|${modoInicial}|${hoy}|${JSON.stringify(repartoInicial)}|${JSON.stringify(precios)}`;
  const [vista, setVista] = useState(firma);
  const reiniciar = () => { setModo(modoInicial); setRep(repartoInicial); setFecha(hoy); };
  if (vista !== firma) { setVista(firma); reiniciar(); }

  const objetivo = fechaReal(fecha) ? precios.find((p) => p.desde <= fecha)?.centavos ?? null : null;
  return (
    <FormAccion accion={accion} boton="Guardar cuenta" deshabilitado={modo === "reparto" && !cuadra(rep, objetivo)} alGuardar={reiniciar}>
      <Fragment key={firma}>
        <input type="hidden" name="concepto" value={concepto} />
        <SelectorCuenta cuentas={cuentas} inicial={cuentaInicial} />
        <Campo id="desde-cuenta" name="desde" type="date" etiqueta="Rige desde" required value={fecha} onChange={(e) => setFecha(e.target.value)}
          ayuda="Si ya hay cobros con la cuenta anterior, elige una fecha posterior." />
        <div className="field cfg-confirma frm-todo"><label><input type="checkbox" name="persona" value="si" defaultChecked={personaInicial} /> Pedir el socio o persona en el asiento</label></div>
        <fieldset className="field cfg-modos frm-todo">
          <legend>Fondo</legend>
          {MODOS.filter(([m]) => m !== "reparto" || puedeRepartir).map(([m, t]) => (
            <label key={m}><input type="radio" name="fondo" value={m} checked={modo === m} onChange={() => setModo(m)} /> {t}</label>
          ))}
        </fieldset>
        {modo === "reparto" && <div className="frm-todo"><Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo} /></div>}
      </Fragment>
    </FormAccion>
  );
}
