"use client";

import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { guardarHabitual } from "./acciones";

// elegido: el vehículo de la ficha.
export function PonerHabitual({ elegido }: { elegido: { persona_id: string; vehiculo_id: string; nombre: string; importe: string } }) {
  const id = elegido.vehiculo_id;
  return (
    <FormAccion key={id} accion={guardarHabitual} boton="Guardar ahorro habitual" aviso>
      <input type="hidden" name="persona" value={elegido.persona_id} /><input type="hidden" name="vehiculo" value={elegido.vehiculo_id} />
      <Campo key={elegido.importe} id={`ha-importe-${id}`} name="importe" className="input num" inputMode="decimal" etiqueta="Ahorro por semana (Bs)" required
        defaultValue={elegido.importe} ayuda="Cobrar lo propone por cada semana que se paga; ahí se puede escribir otro monto." />
    </FormAccion>
  );
}

export function QuitarHabitual({ persona, vehiculo, nombre }: { persona: string; vehiculo: string; nombre: string }) {
  return (
    <FormAccion accion={guardarHabitual} boton={<>Quitar<span className="sr-only"> el ahorro habitual de {nombre}</span></>} aviso secundario>
      <input type="hidden" name="persona" value={persona} />
      <input type="hidden" name="vehiculo" value={vehiculo} />
      <input type="hidden" name="quitar" value="si" />
    </FormAccion>
  );
}
