import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Configuracion } from "@/lib/activos";
import { formatearFecha } from "@/lib/buscar";
import { dinero } from "@/lib/reportes";
import { anularBajaActivo, darBajaActivo, guardarActivo } from "./acciones";
import type { Activo, Categoria } from "./datos";

// Ficha del activo: sirve para dar de alta y para corregir. Las listas llevan key: al guardar, muestran lo guardado y no lo que había al abrir. El código no se escribe: lo numera el sistema.
export function FormActivo({ activo, categorias }: { activo: Activo | null; categorias: Categoria[] }) {
  const fijo = !!activo?.con_depreciacion; // con depreciación registrada, solo la vida útil y el residual cambian, con motivo
  return (
    <FormAccion accion={guardarActivo} boton={activo ? "Guardar cambios" : "Registrar activo"}>
      {activo && <input type="hidden" name="id" value={activo.id} />}
      <Campo id="codigo" name="codigo" etiqueta="Código" readOnly value={activo?.codigo ?? "Se numera solo"} ayuda="Lo asigna el sistema al registrar el activo y no cambia." />
      <div className="field">
        <label htmlFor="categoria">Categoría</label>
        {fijo && <input type="hidden" name="categoria" value={activo.categoria} />}
        <select key={activo?.categoria} id="categoria" name={fijo ? undefined : "categoria"} className="input" defaultValue={activo?.categoria ?? ""} required disabled={fijo} aria-describedby={fijo ? "categoria-a" : undefined}>
          <option value="">Elige una categoría</option>
          {categorias.map((c) => (
            <option key={c.codigo} value={c.codigo}>{c.nombre} · {!c.deprecia ? "no se deprecia" : c.vida_util_anios ? `se deprecia en ${c.vida_util_anios} años` : "falta la vida útil"}</option>
          ))}
        </select>
        {fijo && <span id="categoria-a" className="hint">Con depreciación registrada, la categoría, la compra, la disponibilidad, el costo y lo ya depreciado no se cambian. Si están mal, anula antes su depreciación.</span>}
      </div>
      <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={100} defaultValue={activo?.nombre} ayuda="Como saldrá en la lista y en los reportes." />
      <Campo id="fecha_compra" name="fecha_compra" etiqueta="Fecha de compra" type="date" required readOnly={fijo} defaultValue={activo?.fecha_compra} />
      <Campo id="en_uso_desde" name="en_uso_desde" etiqueta="Disponible para usarse desde" type="date" readOnly={fijo} defaultValue={activo && activo.en_uso_desde !== activo.fecha_compra ? activo.en_uso_desde : ""} ayuda="Vacío si es la fecha de compra. Se deprecia desde ese mes, entero." />
      <Campo id="costo" name="costo" etiqueta="Costo (Bs)" required readOnly={fijo} inputMode="decimal" defaultValue={activo ? String(activo.costo) : ""} ayuda="Lo que costó al comprarlo, con hasta 2 decimales." />
      <Campo id="dep_inicial" name="dep_inicial" etiqueta="Ya depreciado antes de usar el sistema (Bs)" readOnly={fijo} inputMode="decimal" defaultValue={activo && Number(activo.dep_inicial) > 0 ? String(activo.dep_inicial) : ""} ayuda="Solo para lo comprado antes. Vacío si se compró este año o si no se deprecia." />
      <Campo id="dep_inicial_hasta" name="dep_inicial_hasta" etiqueta="Depreciado hasta" type="date" readOnly={fijo} defaultValue={activo?.dep_inicial_hasta ?? ""} ayuda="El último mes ya depreciado, con cualquier día de ese mes. El cálculo sigue desde el siguiente." />
      <Campo id="valor_residual" name="valor_residual" etiqueta="Valor residual (Bs)" inputMode="decimal" defaultValue={activo && Number(activo.valor_residual) > 0 ? String(activo.valor_residual) : ""} ayuda="Lo que se espera que valga al final: no se deprecia. Vacío es cero." />
      <Campo id="vida_util_anios" name="vida_util_anios" etiqueta="Vida útil propia (años)" inputMode="numeric" maxLength={3} defaultValue={activo?.vida_propia ?? ""} ayuda="Vacía es la de su categoría. Solo si este activo dura distinto." />
      {fijo && <Campo id="motivo" name="motivo" etiqueta="Motivo del cambio" maxLength={200} ayuda="Obligatorio si cambias la vida útil o el valor residual. Vale hacia adelante y queda en el historial." />}
      <Campo id="ubicacion" name="ubicacion" etiqueta="Ubicación" maxLength={100} defaultValue={activo?.ubicacion ?? ""} />
      <Campo id="responsable" name="responsable" etiqueta="Responsable" maxLength={100} defaultValue={activo?.responsable ?? ""} />
      <Campo id="asiento_numero" name="asiento_numero" etiqueta="Número del asiento de la compra" inputMode="numeric" defaultValue={activo?.asiento_numero ? String(activo.asiento_numero) : ""} ayuda={activo?.asiento_anulado ? "Este asiento se anuló después de anotarlo. Escribe el que lo reemplaza, o déjalo vacío." : "Opcional. El asiento se hace aparte: aquí solo se anota su número y se comprueba contra los que existen."} />
      <Campo id="asiento_anio" name="asiento_anio" etiqueta="Año del asiento" inputMode="numeric" maxLength={4} defaultValue={activo?.asiento_fecha?.slice(0, 4) ?? ""} ayuda="Solo si el número se repite: cada año la numeración empieza de nuevo." />
      {activo && (
        <div className="field">
          <label htmlFor="estado">Estado</label>
          <select key={activo.estado} id="estado" name="estado" className="input" defaultValue={activo.estado}>
            <option value="en_uso">En uso</option>
            <option value="en_reparacion">En reparación</option>
          </select>
          <span className="hint">Para dejar de tenerlo se da de baja, con su motivo: no se borra.</span>
        </div>
      )}
    </FormAccion>
  );
}

// La baja no borra: deja el activo con su motivo, saca su costo y su depreciación de los libros, y el cambio queda en la bitácora.
export function FormBaja({ activo, recibos, hoy }: { activo: Activo; recibos: Configuracion["recibos"]; hoy: string }) {
  return (
    <FormAccion accion={darBajaActivo} boton="Dar de baja" aviso secundario>
      <input type="hidden" name="id" value={activo.id} />
      <Campo id="baja-fecha" name="fecha" etiqueta="Fecha de la baja" type="date" required defaultValue={hoy} min={activo.fecha_compra} max={hoy} ayuda="Antes se registra la depreciación hasta el mes anterior a esta fecha." />
      <Campo id="baja-motivo" name="motivo" etiqueta="Motivo de la baja" required maxLength={200} ayuda="Venta, robo, rotura. Sale en el asiento y queda en la bitácora." />
      <div className="field">
        <label htmlFor="baja-recibo">Recibo de la venta</label>
        <select id="baja-recibo" name="recibo" className="input" defaultValue="">
          <option value="">No se vendió</option>
          {recibos.map((r) => <option key={r.id} value={r.id}>{r.recibo} · {formatearFecha(r.fecha)} · Bs {dinero(r.importe)}</option>)}
        </select>
        <span className="hint">Si se vendió, primero se cobra en Otros ingresos, con un concepto que vaya a la cuenta de ganancia por venta de activos. Aquí se elige ese recibo.</span>
      </div>
      {!activo.con_depreciacion && !activo.asiento_id && (
        <label className="lib-check">
          <input type="checkbox" name="sin_asiento" value="si" />Este activo nunca estuvo en los libros: darlo de baja sin asiento.
        </label>
      )}
      <label className="lib-check">
        <input type="checkbox" name="confirmo" value="si" data-campo="confirmo" />Confirmo que quiero dar de baja este activo. No se borra: queda el registro y el motivo.
      </label>
      <ErrorCampo name="confirmo" />
    </FormAccion>
  );
}

export function FormAnularBaja({ id }: { id: string }) {
  return (
    <details className="acc">
      <summary>Anular la baja</summary>
      <p className="hint">El activo vuelve a estar en uso, se anula el asiento de la baja y el recibo de la venta queda libre.</p>
      <FormAccion accion={anularBajaActivo} boton="Anular la baja" aviso secundario>
        <input type="hidden" name="id" value={id} />
        <Campo id="anula-motivo" name="motivo" etiqueta="Motivo" required maxLength={200} />
      </FormAccion>
    </details>
  );
}
