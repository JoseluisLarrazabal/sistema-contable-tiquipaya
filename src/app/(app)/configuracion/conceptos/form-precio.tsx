"use client";

import { Fragment, useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { reglaModelo, repartoDe, type Regla } from "@/lib/conceptos";
import { fechaReal } from "@/lib/fechas";
import { parsearMonto } from "@/lib/dinero";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";

// Precio nuevo (solo Contabilidad). Si la cuenta que rige en la fecha escrita reparte entre fondos, el reparto se escribe aquí y tiene que sumar
// el precio: la base guarda precio y reparto juntos o ninguno de los dos. Por eso la regla se elige con la fecha, no con lo que rige hoy.
export function FormPrecio({ accion, concepto, naturaleza, precioInicial, hoy, fondos, reglas, pideConfirmar }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; naturaleza: string; precioInicial: string; hoy: string;
  fondos: FondoOpcion[]; reglas: Regla[]; pideConfirmar: boolean;
}) {
  // La regla que manda, elegida como la base (la de moneda propia primero), con su reparto en texto. Un precio con fecha pasada
  // se reparte entre los fondos de la regla de hoy, que es con la que se contabiliza.
  // shortcut: si la regla de hoy ya no reparte, la pantalla no ofrece corregir el reparto de un precio pasado (la base sí lo acepta).
  const reglaEn = (f: string) => {
    const r = reglaModelo(reglas, naturaleza, f < hoy ? hoy : f), rep = r && repartoDe(r);
    return r ? { reparto: rep ? Object.fromEntries(rep.map((x) => [x.fondo, String(x.importe).replace(".", ",")])) : null } : undefined;
  };
  const inicial = reglaEn(hoy)?.reparto ?? {};
  const [precio, setPrecio] = useState(precioInicial);
  const [fecha, setFecha] = useState(hoy);
  const [rep, setRep] = useState(inicial);
  // Cuando la página trae datos nuevos (tras guardar), el formulario vuelve a armarse con ellos.
  const firma = `${precioInicial}|${hoy}|${JSON.stringify(reglas.map((r) => [r.id, r.desde, r.moneda, r.lineas.map((l) => l.fondos)]))}`;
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
        <Campo id="desde-precio" name="desde" type="date" etiqueta="Rige desde" required value={fecha} ayuda="Puede ser una fecha futura. La nivelación de una gestión pasada usa el precio que regía en ella: cárgalo con una fecha de ese año. Si ya hay cobros a ese precio no cambia el importe: solo se corrige su reparto por fondo, con el mismo importe y la misma fecha."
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
