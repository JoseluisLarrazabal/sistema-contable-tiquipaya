import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Configuracion } from "@/lib/activos";
import type { Categoria } from "../../contabilidad/activos/datos";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { guardarActivoCategoria } from "./acciones";

// Crea una categoría o corrige la que se abrió. Las cuentas se pueden dejar para después: sin ellas no se registra la depreciación.
export function FormCategoria({ c, conf }: { c: Categoria | null; conf: Configuracion }) {
  const id = c?.codigo ?? "nueva", cuentas = (para: string) => conf.cuentas.filter((x) => x.para === para);
  return (
    <FormAccion key={JSON.stringify(c)} accion={guardarActivoCategoria} boton={c ? "Guardar cambios" : "Crear categoría"} secundario={!!c}>
      {c && <input type="hidden" name="editar" value="si" />}
      <Campo id={`codigo-${id}`} name="codigo" etiqueta="Código" required maxLength={20} spellCheck={false} readOnly={!!c} defaultValue={c?.codigo} ayuda={c ? "No cambia." : "Corto y sin espacios, como MAQ. Se usa en mayúsculas y no cambia."} />
      <Campo id={`nombre-${id}`} name="nombre" etiqueta="Nombre" required maxLength={100} defaultValue={c?.nombre} />
      <label className="lib-check"><input type="checkbox" name="deprecia" value="si" defaultChecked={c?.deprecia ?? true} />Se deprecia</label>
      <Campo id={`vida-${id}`} name="vida_util_anios" etiqueta="Vida útil (años)" inputMode="numeric" defaultValue={c?.vida_util_anios ?? ""} ayuda="De 1 a 100 años. Si la contadora todavía no la confirmó, déjala vacía. Si no se deprecia, va vacía. Un cambio vale hacia adelante: lo ya registrado no se toca." />
      {c && <Campo id={`motivo-${id}`} name="motivo" etiqueta="Motivo del cambio de la vida útil" maxLength={200} ayuda="Se pide si la categoría ya tiene depreciación registrada." />}
      <SelectorCuenta name="cuenta_activo" etiqueta="Cuenta del activo (su costo)" cuentas={cuentas("activo")} inicial={c?.cuenta_activo} />
      <SelectorCuenta name="cuenta_gasto" etiqueta="Cuenta del gasto de depreciación" cuentas={cuentas("gasto")} inicial={c?.cuenta_gasto} />
      <SelectorCuenta name="cuenta_acumulada" etiqueta="Cuenta de la depreciación acumulada" cuentas={cuentas("acumulada")} inicial={c?.cuenta_acumulada} />
      <div className="field">
        <label htmlFor={`fondo-${id}`}>Fondo que paga la depreciación</label>
        <select id={`fondo-${id}`} name="fondo" className="input" defaultValue={c?.fondo ?? ""}>
          <option value="">Sin elegir</option>
          {conf.fondos.filter((f) => !f.cerrado || f.codigo === c?.fondo).map((f) => <option key={f.codigo} value={f.codigo}>{f.codigo} · {f.nombre}{f.cerrado && " (cerrado)"}</option>)}
        </select>
        <ErrorCampo name="fondo" />
      </div>
    </FormAccion>
  );
}
