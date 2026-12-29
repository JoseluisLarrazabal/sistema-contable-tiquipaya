import { textoAhorro } from "@/lib/ahorro-habitual";
import { formatearBs } from "@/lib/dinero";
import { PonerHabitual, QuitarHabitual } from "./poner";

// El ahorro habitual de un vehículo en una ficha. importe en centavos; puede: quien mira registra ahorro.
export function HabitualDeVehiculo({ persona, vehiculo, nombre, placa, importe, puede }: { persona: string; vehiculo: string; nombre: string; placa: string; importe: number | undefined; puede: boolean }) {
  return (
    <>
      <p className="hint"><span className="num">{placa}</span>: {importe === undefined ? "sin ahorro habitual." : <><b className="num">{formatearBs(importe)}</b> por semana.</>}</p>
      {puede && <details className="acc" name="acciones">
        <summary>{importe === undefined ? "Poner" : "Cambiar o quitar el"} ahorro habitual de {placa}</summary>
        <PonerHabitual elegido={{ persona_id: persona, vehiculo_id: vehiculo, nombre: `${nombre} · ${placa}`, importe: importe === undefined ? "" : textoAhorro(importe) }} />
        {importe !== undefined && <QuitarHabitual persona={persona} vehiculo={vehiculo} nombre={`${nombre}, ${placa}`} />}
      </details>}
    </>
  );
}
