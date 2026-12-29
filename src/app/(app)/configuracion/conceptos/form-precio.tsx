"use client";

import { Fragment, useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { reglaEn, repartoDe, type Regla, type Tarifa } from "@/lib/conceptos";
import { fechaReal } from "@/lib/fechas";
import { formatearBs, parsearMonto } from "@/lib/dinero";
import { Reparto, cuadra, type FondoOpcion } from "./reparto";

// Precio nuevo (solo Contabilidad). El reparto entre fondos se escribe aquí y tiene que sumar el precio: la base guarda las dos cosas o ninguna.
// El del precio vigente es el de la cuenta que rige en la fecha escrita; un precio que ya tiene sucesor guarda el suyo y se corrige aquí.
export function FormPrecio({ accion, concepto, naturaleza, precioInicial, hoy, fondos, reglas, precios, pideConfirmar, ayudaFecha }: {
  accion: (f: FormData) => Promise<Estado>; concepto: string; naturaleza: string; precioInicial: string; hoy: string;
  fondos: FondoOpcion[]; reglas: Regla[]; precios: Tarifa[]; pideConfirmar: boolean; ayudaFecha?: string;
}) {
  // Qué reparto se pide para la fecha escrita, con lo que ya se sabe de él. Sin reparto que pedir: undefined.
  const repartoEn = (f: string) => {
    const sucedido = precios.some((t) => t.vigente_desde > f && t.vigente_desde <= hoy);
    const regla = reglaEn(reglas, naturaleza, f < hoy ? hoy : f);
    const conocido = (sucedido ? precios.find((t) => t.vigente_desde === f)?.reparto : null) ?? (regla ? repartoDe(regla) : null);
    // Aunque la cuenta de hoy ya no reparta, un precio con sucesor puede tener cobros sin contabilizar de cuando sí.
    if (!conocido) return sucedido && reglas.some((r) => r.sentido === "entrada" && repartoDe(r)) ? { valores: {}, opcional: true } : undefined;
    const ofrecido = conocido.filter((x) => fondos.some((o) => o.codigo === x.fondo));
    return { valores: Object.fromEntries(ofrecido.map((x) => [x.fondo, String(x.importe).replace(".", ",")])) as Record<string, string>, opcional: false };
  };
  const inicial: Record<string, string> = repartoEn(hoy)?.valores ?? {};
  const [precio, setPrecio] = useState(precioInicial);
  const [fecha, setFecha] = useState(hoy);
  const [rep, setRep] = useState(inicial);
  // Cuando la página trae datos nuevos (tras guardar), el formulario vuelve a armarse con ellos.
  const firma = `${precioInicial}|${hoy}|${JSON.stringify([reglas.map((r) => [r.id, r.desde, r.moneda, r.lineas.map((l) => l.fondos)]), precios.map((t) => [t.vigente_desde, t.precio, t.reparto])])}`;
  const [vista, setVista] = useState(firma);
  const reiniciar = () => { setPrecio(precioInicial); setFecha(hoy); setRep(inicial); };
  if (vista !== firma) { setVista(firma); reiniciar(); }

  const pide = fechaReal(fecha) ? repartoEn(fecha) : undefined;
  const anterior = precios.find((t) => t.vigente_desde === fecha);
  const objetivo = parsearMonto(precio);
  const escrito = Object.values(rep).some((v) => v.trim() !== "");
  const bloquear = !!pide && (escrito || !pide.opcional) && (objetivo === null || objetivo <= 0 || !cuadra(rep, objetivo));
  return (
    <FormAccion accion={accion} boton="Guardar precio" deshabilitado={bloquear} alGuardar={reiniciar}>
      <Fragment key={firma}>
        <input type="hidden" name="concepto" value={concepto} />
        <Campo id="precio" name="precio" etiqueta="Precio (Bs)" inputMode="decimal" required value={precio} onChange={(e) => setPrecio(e.target.value)} />
        <Campo id="desde-precio" name="desde" type="date" etiqueta="Rige desde" required value={fecha} ayuda={ayudaFecha ?? "Puede ser una fecha futura. La nivelación de una gestión pasada usa el precio que regía en ella: cárgalo con una fecha de ese año. A un precio anterior con cobros solo se le corrige el reparto, con el mismo importe y la misma fecha."}
          onChange={(e) => { setFecha(e.target.value); setRep((fechaReal(e.target.value) ? repartoEn(e.target.value)?.valores : null) ?? {}); }} />
        {anterior && <p className="hint frm-todo">En esa fecha ya hay un precio de {formatearBs(Math.round(anterior.precio * 100))}.</p>}
        {pideConfirmar && (
          <div className="field cfg-confirma"><label><input type="checkbox" name="confirmo" value="si" /> Confirmo el cambio de precio</label>
            <span className="hint">Este concepto es de precio estable.</span><ErrorCampo name="confirmo" /></div>
        )}
        {pide && <div className="frm-todo">
          {pide.opcional && <p className="hint">La cuenta de hoy ya no reparte. Llena el reparto solo si quedan cobros sin contabilizar de cuando sí.</p>}
          <Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo && objetivo > 0 ? objetivo : null} />
        </div>}
      </Fragment>
    </FormAccion>
  );
}
