import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { enGrupos, valores, type Configuracion, type TipoMovimiento } from "@/lib/activos";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { dinero } from "@/lib/reportes";
import { anularBajaActivo, anularMovimiento, darBajaActivo, guardarActivo, reclasificarActivo, registrarDeterioro, registrarMejora } from "./acciones";
import type { Activo, Categoria } from "./datos";

export const vidaDe = (c: Categoria) => (!c.deprecia ? "no se deprecia" : c.vida_util_anios ? `se deprecia en ${c.vida_util_anios} años` : "falta la vida útil");

// Las categorías en sus grupos, para el alta, la ficha y «Reclasificar».
export function OpcionesCategoria({ categorias, texto }: { categorias: Categoria[]; texto: (c: Categoria) => string }) {
  return enGrupos(categorias).map((g) => (
    <optgroup key={g.grupo} label={g.grupo}>
      {g.categorias.map((c) => <option key={c.codigo} value={c.codigo}>{texto(c)}</option>)}
    </optgroup>
  ));
}

// Corregir la ficha de un activo (el alta está en form-alta). Las listas llevan key: al guardar, muestran lo guardado y no lo que había al abrir.
export function FormActivo({ activo, categorias }: { activo: Activo; categorias: Categoria[] }) {
  const comprado = !!activo.compra_operacion_id; // su compra movió dinero: categoría, fecha y costo quedan como se registraron
  const contado = activo.con_depreciacion || activo.con_movimientos; // lo que ya está contado en los libros no se corrige aquí
  const fijo = comprado || contado;
  return (
    <FormAccion accion={guardarActivo} boton="Guardar cambios">
      <input type="hidden" name="id" value={activo.id} />
      <Campo id="codigo" name="codigo" etiqueta="Código" readOnly value={activo.codigo} ayuda="Lo asigna el sistema al registrar el activo y no cambia." />
      <div className="field">
        <label htmlFor="categoria">Categoría</label>
        {fijo && <input type="hidden" name="categoria" value={activo.categoria} />}
        <select key={activo.categoria} id="categoria" name={fijo ? undefined : "categoria"} className="input" defaultValue={activo.categoria} required disabled={fijo} aria-describedby={fijo ? "categoria-a" : undefined}>
          <option value="">Elige una categoría</option>
          <OpcionesCategoria categorias={categorias} texto={(c) => `${c.nombre} · ${vidaDe(c)}`} />
        </select>
        {fijo && <span id="categoria-a" className="hint">{contado
          ? "Con depreciación, mejoras, reclasificaciones o deterioro registrados, la categoría, la compra, la disponibilidad, el costo y lo ya depreciado no se cambian. Si están mal, anula antes esos registros."
          : "La categoría, la fecha de compra y el costo son los de la compra registrada. Si están mal, anula la compra y regístrala de nuevo."} La categoría se cambia con «Reclasificar».</span>}
      </div>
      <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={100} defaultValue={activo.nombre} ayuda="Como saldrá en la lista y en los reportes." />
      <Campo id="fecha_compra" name="fecha_compra" etiqueta="Fecha de compra" type="date" required readOnly={fijo} defaultValue={activo.fecha_compra} />
      <Campo id="en_uso_desde" name="en_uso_desde" etiqueta="Disponible para usarse desde" type="date" readOnly={contado} defaultValue={activo.en_uso_desde !== activo.fecha_compra ? activo.en_uso_desde : ""} ayuda="Vacío si es la fecha de compra. Se deprecia desde ese mes, entero." />
      <Campo id="costo" name="costo" etiqueta="Costo (Bs)" required readOnly={fijo} inputMode="decimal" defaultValue={String(activo.costo)} ayuda="Lo que costó al comprarlo, con hasta 2 decimales." />
      {!comprado && <>
        <Campo id="dep_inicial" name="dep_inicial" etiqueta="Ya depreciado antes de usar el sistema (Bs)" readOnly={contado} inputMode="decimal" defaultValue={Number(activo.dep_inicial) > 0 ? String(activo.dep_inicial) : ""} ayuda="Solo para lo comprado antes. Vacío si se compró este año o si no se deprecia." />
        <Campo id="dep_inicial_hasta" name="dep_inicial_hasta" etiqueta="Depreciado hasta" type="date" readOnly={contado} defaultValue={activo.dep_inicial_hasta ?? ""} ayuda="El último mes ya depreciado, con cualquier día de ese mes. El cálculo sigue desde el siguiente." />
      </>}
      <Campo id="valor_residual" name="valor_residual" etiqueta="Valor residual (Bs)" inputMode="decimal" defaultValue={Number(activo.valor_residual) > 0 ? String(activo.valor_residual) : ""} ayuda="Lo que se espera que valga al final: no se deprecia. Vacío es cero." />
      <Campo id="vida_util_anios" name="vida_util_anios" etiqueta="Vida útil propia (años)" inputMode="numeric" maxLength={3} defaultValue={activo.vida_propia ?? ""} ayuda="Vacía es la de su categoría. Solo si este activo dura distinto." />
      {activo.con_depreciacion && <Campo id="motivo" name="motivo" etiqueta="Motivo del cambio" maxLength={200} ayuda="Obligatorio si cambias la vida útil o el valor residual. Vale hacia adelante y queda en el historial." />}
      <Campo id="ubicacion" name="ubicacion" etiqueta="Ubicación" maxLength={100} defaultValue={activo.ubicacion ?? ""} />
      <Campo id="responsable" name="responsable" etiqueta="Responsable" maxLength={100} defaultValue={activo.responsable ?? ""} />
      {!comprado && <>
        <Campo id="asiento_numero" name="asiento_numero" etiqueta="Número del asiento de la compra" inputMode="numeric" defaultValue={activo.asiento_numero ? String(activo.asiento_numero) : ""} ayuda={activo.asiento_anulado ? "Este asiento se anuló después de anotarlo. Escribe el que lo reemplaza, o déjalo vacío." : "Opcional. Si la compra se anotó en un asiento, escribe su número: se comprueba contra los que existen."} />
        <Campo id="asiento_anio" name="asiento_anio" etiqueta="Año del asiento" inputMode="numeric" maxLength={4} defaultValue={activo.asiento_fecha?.slice(0, 4) ?? ""} ayuda="Solo si el número se repite: cada año la numeración empieza de nuevo." />
      </>}
      <div className="field">
        <label htmlFor="estado">Estado</label>
        <select key={activo.estado} id="estado" name="estado" className="input" defaultValue={activo.estado}>
          <option value="en_uso">En uso</option>
          <option value="en_reparacion">En reparación</option>
        </select>
        <span className="hint">Para dejar de tenerlo se da de baja, con su motivo: no se borra.</span>
      </div>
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
      {!activo.con_depreciacion && !activo.con_movimientos && !activo.asiento_id && (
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

// Mejora, reclasificación y deterioro: cada uno con su motivo, queda en el historial y se anula desde ahí.
export function FormMejora({ activo }: { activo: Activo }) {
  return (
    <details className="acc">
      <summary>Registrar una mejora</summary>
      <p className="hint">Una mejora aumenta la capacidad, el rendimiento o la vida del bien y suma a su costo. Una reparación lo deja como estaba y es gasto, no va aquí. El criterio lo da la contadora.</p>
      <p className="hint">El dinero ya salió por una compra o un egreso: se anota el número de su asiento, que tiene que haber cargado la cuenta de este activo. La mejora toma la fecha de ese asiento y otro, del mismo día, pasa el importe a la subcuenta del activo sin cambiar el saldo de la cuenta.</p>
      <FormAccion accion={registrarMejora} boton="Registrar la mejora" aviso secundario>
        <input type="hidden" name="id" value={activo.id} />
        <input type="hidden" name="neto" value={(valores(activo).neto / 100).toFixed(2)} />
        <Campo id="mej-asiento" name="asiento_numero" etiqueta="Número del asiento que la pagó" required inputMode="numeric" maxLength={12} />
        <Campo id="mej-anio" name="asiento_anio" etiqueta="Año del asiento" inputMode="numeric" maxLength={4} ayuda="Solo si el número se repite entre años." />
        <Campo id="mej-importe" name="importe" etiqueta="Importe que suma al costo (Bs)" required inputMode="decimal" />
        {activo.deprecia && <Campo id="mej-vida" name="vida_util_anios" etiqueta="Nueva vida útil total (años)" inputMode="numeric" maxLength={3} ayuda={`Vacía si la mejora no la alarga${activo.vida_util_anios ? `: hoy son ${activo.vida_util_anios}` : ""}.`} />}
        <Campo id="mej-motivo" name="motivo" etiqueta="Qué se hizo" required maxLength={200} />
      </FormAccion>
    </details>
  );
}

export function FormReclasificar({ activo, categorias, hoy }: { activo: Activo; categorias: Categoria[]; hoy: string }) {
  return (
    <details className="acc">
      <summary>Reclasificar</summary>
      <p className="hint">Pasa el activo a otra categoría con su asiento: el costo, y la depreciación que tenga, de las cuentas de una a las de la otra. Es el paso de una obra en curso terminada a su edificación.</p>
      <FormAccion accion={reclasificarActivo} boton="Reclasificar" aviso secundario>
        <input type="hidden" name="id" value={activo.id} />
        <div className="field">
          <label htmlFor="rec-categoria">Categoría nueva</label>
          <select id="rec-categoria" name="categoria" className="input" defaultValue="" required>
            <option value="">Elige una categoría</option>
            <OpcionesCategoria categorias={categorias.filter((c) => c.codigo !== activo.categoria)} texto={(c) => (c.deprecia ? c.nombre : `${c.nombre} · no se deprecia`)} />
          </select>
          <ErrorCampo name="categoria" />
        </div>
        <Campo id="rec-fecha" name="fecha" etiqueta="Fecha de la reclasificación" type="date" required defaultValue={hoy} min={activo.fecha_compra} max={hoy} />
        {!activo.deprecia && <Campo id="rec-disponible" name="disponible" etiqueta="Disponible para usarse desde" type="date" ayuda="Vacío es la fecha de la reclasificación. Empieza a depreciarse ese mes, entero." />}
        <Campo id="rec-motivo" name="motivo" etiqueta="Motivo" required maxLength={200} />
      </FormAccion>
    </details>
  );
}

export function FormDeterioro({ activo, hoy }: { activo: Activo; hoy: string }) {
  const neto = valores(activo).neto, tope = Math.max(0, neto - aCentavos(Number(activo.valor_residual)));
  return (
    <details className="acc">
      <summary>Registrar un deterioro</summary>
      <p className="hint">Cuando el bien vale menos de lo que dicen los libros (daño, abandono). Baja su valor neto y la cuota de los meses que quedan. Como mucho Bs {formatearMonto(tope)}: el valor neto menos el residual. Para revertirlo se anula el registro.</p>
      <FormAccion accion={registrarDeterioro} boton="Registrar el deterioro" aviso secundario>
        <input type="hidden" name="id" value={activo.id} />
        <input type="hidden" name="neto" value={(neto / 100).toFixed(2)} />
        <Campo id="det-fecha" name="fecha" etiqueta="Fecha del deterioro" type="date" required defaultValue={hoy} min={activo.fecha_compra} max={hoy} />
        <Campo id="det-importe" name="importe" etiqueta="Importe (Bs)" required inputMode="decimal" />
        <Campo id="det-motivo" name="motivo" etiqueta="Motivo" required maxLength={200} />
      </FormAccion>
    </details>
  );
}

const ANULAR: Record<TipoMovimiento, string> = {
  mejora: "La mejora deja de sumar al costo y se anula el pase a la subcuenta del activo. El asiento que la pagó no se toca.",
  reclasificacion: "Hace el asiento contrario con la misma fecha y el activo vuelve a su categoría.",
  deterioro: "Hace el asiento contrario con la misma fecha y el valor neto vuelve a subir.",
};
export function FormAnularMovimiento({ id, tipo, texto }: { id: string; tipo: TipoMovimiento; texto: string }) {
  return (
    <details className="acc">
      <summary>Anular {texto}</summary>
      <p className="hint">{ANULAR[tipo]} Si hay depreciación registrada desde ese mes, se anula antes.</p>
      <FormAccion accion={anularMovimiento} boton="Anular" aviso secundario>
        <input type="hidden" name="id" value={id} />
        <Campo id={`anula-${id}`} name="motivo" etiqueta="Motivo" required maxLength={200} />
      </FormAccion>
    </details>
  );
}
