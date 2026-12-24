import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { darBajaActivo, guardarActivo } from "./acciones";
import type { Activo, Categoria } from "./datos";

// Ficha del activo: sirve para dar de alta y para corregir. Las listas llevan key: al guardar, muestran lo guardado y no lo que había al abrir. El código no se escribe: lo numera el sistema.
export function FormActivo({ activo, categorias }: { activo: Activo | null; categorias: Categoria[] }) {
  return (
    <FormAccion accion={guardarActivo} boton={activo ? "Guardar cambios" : "Registrar activo"}>
      {activo && <input type="hidden" name="id" value={activo.id} />}
      <Campo id="codigo" name="codigo" etiqueta="Código" readOnly value={activo?.codigo ?? "Se numera solo"} ayuda="Lo asigna el sistema al registrar el activo y no cambia." />
      <div className="field">
        <label htmlFor="categoria">Categoría</label>
        <select key={activo?.categoria} id="categoria" name="categoria" className="input" defaultValue={activo?.categoria ?? ""} required>
          <option value="">Elige una categoría</option>
          {categorias.map((c) => (
            <option key={c.codigo} value={c.codigo}>{c.nombre} · {c.deprecia ? `se deprecia en ${c.vida_util_anios} años` : "no se deprecia"}</option>
          ))}
        </select>
      </div>
      <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={100} defaultValue={activo?.nombre} ayuda="Como saldrá en la lista y en los reportes." />
      <Campo id="fecha_compra" name="fecha_compra" etiqueta="Fecha de compra" type="date" required defaultValue={activo?.fecha_compra} />
      <Campo id="costo" name="costo" etiqueta="Costo (Bs)" required inputMode="decimal" defaultValue={activo ? String(activo.costo) : ""} ayuda="Lo que costó al comprarlo, con hasta 2 decimales." />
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

// La baja no borra: deja el activo con su motivo, y el cambio queda en la bitácora.
export function FormBaja({ id }: { id: string }) {
  return (
    <FormAccion accion={darBajaActivo} boton="Dar de baja" aviso>
      <input type="hidden" name="id" value={id} />
      <Campo id="motivo" name="motivo" etiqueta="Motivo de la baja" required maxLength={200} ayuda="Se guarda en la bitácora junto con el activo." />
      <label className="lib-check">
        <input type="checkbox" name="confirmo" value="si" />Confirmo que quiero dar de baja este activo. No se borra: queda el registro y el motivo.
      </label>
    </FormAccion>
  );
}
