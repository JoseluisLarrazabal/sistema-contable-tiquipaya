"use client";

import { Fragment, useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { cuentaProgramada, modoDeRegla, problemaDeCuenta, reglaEn, repartoDe, type ModoFondo, type Regla } from "@/lib/conceptos";
import { formatearFecha } from "@/lib/buscar";
import { fechaReal } from "@/lib/fechas";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";
import { SelectorCuenta } from "./selector-cuenta";

const MODOS: [ModoFondo, string][] = [["ninguno", "Sin fondo"], ["operacion", "El fondo se elige en cada operación"], ["reparto", "Repartir entre fondos (importes fijos)"]];

// Regla sencilla: una cuenta, con o sin persona y con o sin fondo. El sentido (Debe/Haber) lo arma el sistema según el tipo de concepto.
// El reparto debe sumar el precio que rige en la fecha elegida (precios: [{desde, centavos}], del más reciente al más antiguo).
// Avisa antes de enviar si la cuenta no daría asiento (persona, dólares) y pide confirmar si una versión posterior de la regla tiene otra cuenta.
export function FormCuenta({ accion, concepto, naturaleza, cuentas, cuentaInicial, personaInicial, exigePersona, importeLibre, ocultas, versiones, modoInicial, repartoInicial, fondos, precios, hoy, puedeRepartir, cambiaFondo }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; naturaleza: string; cuentas: { codigo: string; nombre: string; moneda: string; requiere_auxiliar: boolean }[];
  cuentaInicial: string | null; personaInicial: boolean; exigePersona: boolean; importeLibre: boolean; ocultas: { codigo: string; nombre: string }[]; versiones: Regla[]; modoInicial: ModoFondo;
  repartoInicial: Record<string, string>; fondos: FondoOpcion[]; precios: { desde: string; centavos: number }[]; hoy: string; puedeRepartir: boolean; cambiaFondo: boolean; // false: solo Contabilidad cambia el fondo; se envía el que rige en la fecha elegida
}) {
  const [modo, setModo] = useState<ModoFondo>(modoInicial);
  const [codigo, setCodigo] = useState(cuentaInicial ?? "");
  const [persona, setPersona] = useState(personaInicial);
  const [rep, setRep] = useState(repartoInicial);
  const [fecha, setFecha] = useState(hoy);
  // Cuando la página trae datos nuevos (tras guardar), el formulario vuelve a armarse con ellos.
  const firma = `${cuentaInicial}|${personaInicial}|${modoInicial}|${hoy}|${JSON.stringify(repartoInicial)}|${JSON.stringify(precios)}`;
  const [vista, setVista] = useState(firma);
  const reiniciar = () => { setModo(modoInicial); setRep(repartoInicial); setFecha(hoy); setPersona(personaInicial); };
  if (vista !== firma) { setVista(firma); reiniciar(); }

  const problema = problemaDeCuenta(cuentas.find((c) => c.codigo === codigo), { exigePersona, persona, importeLibre });
  const choque = codigo && fechaReal(fecha) ? cuentaProgramada(versiones, naturaleza, fecha, codigo) : null;
  const regla = cambiaFondo || !fechaReal(fecha) ? undefined : reglaEn(versiones, naturaleza, fecha);
  const objetivo = fechaReal(fecha) ? precios.find((p) => p.desde <= fecha)?.centavos ?? null : null;
  return (
    <FormAccion accion={accion} boton="Guardar cuenta" deshabilitado={(cambiaFondo && modo === "reparto" && !cuadra(rep, objetivo)) || !!problema} alGuardar={reiniciar}>
      <Fragment key={firma}>
        <input type="hidden" name="concepto" value={concepto} />
        <SelectorCuenta cuentas={cuentas} inicial={cuentaInicial} onCodigo={setCodigo} ocultas={ocultas} />
        <Campo id="desde-cuenta" name="desde" type="date" etiqueta="Rige desde" required value={fecha} onChange={(e) => setFecha(e.target.value)}
          ayuda="Si ya hay cobros con la cuenta anterior, elige una fecha posterior." />
        <div className="field cfg-confirma frm-todo"><label><input type="checkbox" name="persona" value="si" checked={persona} onChange={(e) => setPersona(e.target.checked)} /> Pedir el socio o persona en el asiento</label>
          {problema && <span className="hint cfg-alerta" role="status">{problema}</span>}</div>
        {choque && (
          <div className="field cfg-confirma frm-todo"><label><input type="checkbox" name="confirmo" value="si" /> Confirmo guardar así</label>
            <span className="hint cfg-alerta">Desde el {formatearFecha(choque.desde)} ya está programada la cuenta {choque.cuenta}: ese día vuelve esa cuenta y este cambio se deshace. Programa también ese cambio si no es lo que quieres.</span>
            <ErrorCampo name="confirmo" /></div>
        )}
        {!cambiaFondo ? <><input type="hidden" name="fondo" value={modoDeRegla(regla)} />{(regla && repartoDe(regla) || []).map((x) => <input key={x.fondo} type="hidden" name={`rep.${x.fondo}`} value={String(x.importe).replace(".", ",")} />)}
          <p className="hint frm-todo">El fondo no cambia: solo Contabilidad lo cambia, en «Distribución por fondo».</p></> : <fieldset className="field cfg-modos frm-todo">
          <legend>Fondo</legend>
          {MODOS.filter(([m]) => m !== "reparto" || puedeRepartir).map(([m, t]) => (
            <label key={m}><input type="radio" name="fondo" value={m} checked={modo === m} onChange={() => setModo(m)} /> {t}</label>
          ))}
        </fieldset>}
        {cambiaFondo && modo === "reparto" && <div className="frm-todo"><Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo} /></div>}
      </Fragment>
    </FormAccion>
  );
}
