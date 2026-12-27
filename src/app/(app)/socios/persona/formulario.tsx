import { guardarPersona } from "../acciones";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { hoyIso } from "@/lib/fechas";
import type { Persona } from "../datos";

// Sin "use client": es un Server Component que arma los campos y se los pasa a FormAccion.
// conAhorro: solo en el alta y para quien registra ahorro; después se cambia en la ficha.
export function FormPersona({ persona, conAhorro = false }: { persona?: Persona; conAhorro?: boolean }) {
  const p = persona;
  return (
    <FormAccion accion={guardarPersona} boton={p ? "Guardar datos" : "Registrar persona"}>
      {p && <input type="hidden" name="id" value={p.id} />}
      <Campo id="nombre" name="nombre" etiqueta="Nombre completo" required maxLength={120} defaultValue={p?.nombre} />
      <div className="field">
        <label htmlFor="tipo">Tipo</label>
        <select id="tipo" name="tipo" className="input" defaultValue={p?.tipo ?? "natural"}>
          <option value="natural">Persona natural</option>
          <option value="juridica">Persona jurídica</option>
        </select>
      </div>
      <Campo id="documento" name="documento" etiqueta="Documento (CI o NIT)" maxLength={30} defaultValue={p?.documento ?? ""} ayuda="No se puede repetir en la organización." />
      <Campo id="telefono" name="telefono" etiqueta="Teléfono" type="tel" maxLength={30} defaultValue={p?.telefono ?? ""} />
      <Campo id="direccion" name="direccion" etiqueta="Dirección" maxLength={200} defaultValue={p?.direccion ?? ""} />
      <Campo id="fecha_nacimiento" name="fecha_nacimiento" type="date" min="1900-01-01" max={hoyIso()} etiqueta="Fecha de nacimiento (opcional)" ayuda="La ven Contabilidad y Administración." defaultValue={p?.fecha_nacimiento ?? ""} />
      <Campo id="tipo_ingreso" name="tipo_ingreso" etiqueta="Tipo de ingreso (opcional)" maxLength={60} defaultValue={p?.tipo_ingreso ?? ""} />
      {!p && <Campo id="codigo" name="codigo" etiqueta="Código (opcional)" maxLength={20} ayuda="Vacío: el sistema asigna PER-0001, PER-0002…" />}
      {!p && conAhorro && <Campo id="ahorro" name="ahorro" className="input num" inputMode="decimal" etiqueta="Ahorro habitual por semana (Bs), opcional" ayuda="Cobrar lo propone al vender hojas de ruta. Vacío: no se guarda nada." />}
    </FormAccion>
  );
}
