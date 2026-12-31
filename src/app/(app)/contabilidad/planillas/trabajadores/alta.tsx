"use client";

import { useState } from "react";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion, useCampo } from "@/components/form-accion";
import { registrarTrabajador } from "../acciones";

function Persona() {
  const [persona, setPersona] = useState<{ id: string; nombre: string } | null>(null);
  const { error, idError } = useCampo("persona");
  return (
    <div className="field frm-todo" data-campo="persona" tabIndex={-1}>
      <CajaBusqueda etiqueta="Persona" placeholder="Nombre, documento o código" unaPorPersona errorId={error && !persona ? idError : undefined}
        alElegir={(x) => setPersona({ id: x.persona_id, nombre: `${x.nombre} · Cód. ${x.persona_codigo}` })} alEditar={() => setPersona(null)} />
      <input type="hidden" name="persona" value={persona?.id ?? ""} />
      <p className="hint" role="status">{persona?.nombre ?? "Un socio que además trabaja, o quien vuelve: elige de la lista."}</p>
      {!persona && <ErrorCampo name="persona" />}
    </div>
  );
}

export function Alta() {
  const [registrada, setRegistrada] = useState(false);
  return (
    <FormAccion accion={registrarTrabajador} boton="Registrar trabajador" aviso>
      <label className="chk frm-todo"><input type="checkbox" name="registrada" value="si" checked={registrada} onChange={(e) => setRegistrada(e.target.checked)} /><span>Ya está registrado en el sistema</span></label>
      {registrada ? <Persona /> : (
        <>
          <Campo id="alta-nombre" name="nombre" etiqueta="Nombre completo" maxLength={120} required />
          <Campo id="alta-documento" name="documento" etiqueta="C.I." maxLength={30} required ayuda="Solo el número y el complemento si tiene, sin el departamento." />
          <Campo id="alta-telefono" name="telefono" type="tel" etiqueta="Teléfono (opcional)" maxLength={30} />
        </>
      )}
      <Campo id="alta-ingreso" name="ingreso" type="date" etiqueta="Fecha de ingreso" required ayuda="La real, aunque sea anterior al sistema: cuenta para la antigüedad." />
      <Campo id="alta-cargo" name="cargo" etiqueta="Cargo (opcional)" maxLength={80} />
      <Campo id="alta-haber" name="haber" className="input num" inputMode="decimal" etiqueta="Haber básico del mes (Bs)" required />
    </FormAccion>
  );
}
