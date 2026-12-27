import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import type { CuentaPlan } from "@/lib/cuentas-plan";
import { dinero } from "@/lib/reportes";
import type { CambioPlan } from "../configuracion/datos";
import { Tabla } from "../configuracion/pagina";
import { SelectorCuenta } from "../configuracion/conceptos/selector-cuenta";
import { guardarEquivalencias, pasarSaldos } from "./acciones";

const saldo = (n: number) => (n === 0 ? "sin saldo por pasar" : `Bs ${dinero(Math.abs(n))} al ${n > 0 ? "Debe" : "Haber"}`);

// CTB-07. Aparece mientras queden saldos en un plan anterior. Las equivalencias se pueden preparar antes de que rija el plan nuevo.
export function PasarSaldos({ c, cuentas }: { c: CambioPlan; cuentas: CuentaPlan[] }) {
  const elegibles = cuentas.filter((x) => x.imputable && x.activa);
  // Una que ya pasó se vuelve a elegir solo si su destino dejó de servir.
  const quieta = (x: CambioPlan["cambian"][number]) => Boolean(x.fijo || (x.pasada && x.destino));
  const editables = c.cambian.filter((x) => !quieta(x)), quietas = c.cambian.filter(quieta);
  return (
    <section aria-labelledby="pasar-saldos">
      <h2 id="pasar-saldos" className="sec">Pasar los saldos al plan {c.codigo}</h2>
      <p className="hint">{c.nombre}: rige desde el {formatearFecha(c.desde)}. Cuentas con saldo en el plan anterior: {c.con_saldo}. Cada saldo pasa con su socio, su fondo y su deuda. Los asientos anteriores no cambian.</p>
      {quietas.length > 0 && (
        <Tabla etiqueta="Cuentas que no se pueden cambiar aquí">
          <thead><tr><th>Cuenta anterior</th><th>Nombre</th><th className="num">Saldo</th><th>Qué pasa</th></tr></thead>
          <tbody>{quietas.map((x) => (
            <tr key={x.codigo}><td>{x.codigo}</td><td>{x.nombre}</td><td className="num">{saldo(x.saldo)}</td>
              <td>{x.fijo ? `Es de ${x.fijo}: agrégala con el mismo código en el plan nuevo.` : `Ya pasó a la ${x.destino}.`}</td></tr>
          ))}</tbody>
        </Tabla>
      )}
      {editables.length > 0 && (
        <div className="caja">
          <h3>Cuentas que cambian de código</h3>
          <p className="hint">Elige a qué cuenta del plan nuevo pasa cada una. Tiene que ser de la misma clase y moneda. Si una cuenta conserva su código y aparece aquí, es porque en el plan nuevo exige socio y su saldo no lo tiene, o está apagada.</p>
          <FormAccion key={JSON.stringify(editables)} accion={guardarEquivalencias} boton="Guardar equivalencias" secundario>
            <input type="hidden" name="plan" value={c.plan} />
            {editables.map((x) => (
              <div key={x.codigo}>
                <input type="hidden" name="origen" value={x.codigo} />
                <SelectorCuenta name={`eq-${x.codigo}`} etiqueta={`${x.codigo} · ${x.nombre} (${saldo(x.saldo)})`} inicial={x.destino}
                  cuentas={elegibles.filter((d) => d.clase === x.clase && d.moneda === x.moneda)} />
              </div>
            ))}
          </FormAccion>
        </div>
      )}
      <div className="caja">
        {!c.rige ? <p>Los saldos se pasan desde el {formatearFecha(c.desde)}, antes del primer cobro del día.</p>
          : c.faltan > 0 ? <p>Cuentas sin destino: {c.faltan}. Complétalas para poder pasar los saldos.</p>
          : (
            <FormAccion accion={pasarSaldos} boton="Pasar los saldos" aviso>
              <input type="hidden" name="plan" value={c.plan} />
              <div className="field cfg-confirma">
                <label><input type="checkbox" name="confirmo" value={c.plan} required /><span>Confirmo: pasar los saldos al plan {c.codigo}. No se puede deshacer.</span></label>
              </div>
            </FormAccion>
          )}
      </div>
    </section>
  );
}
