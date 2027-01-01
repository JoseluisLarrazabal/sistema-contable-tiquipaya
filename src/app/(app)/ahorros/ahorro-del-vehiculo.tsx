import { formatearPlaca } from "@/lib/buscar";
import { estadoDelVehiculo } from "@/lib/tesoreria-entrada";
import type { Vehiculo } from "../socios/datos";
import { crearCliente } from "@/lib/supabase/server";
import { monto } from "../cuentas/comun";
import type { Saldo } from "./acciones";
import { ahorraDesde, type PrimeraSemana } from "@/lib/ahorro-habitual";
import { ahorroHabitual } from "./habitual/datos";
import { HabitualDeVehiculo } from "./habitual/de-vehiculo";

// Lo ahorrado en un vehículo, para su ficha, y su ahorro habitual si es de hoja de ruta. puede: quien mira registra ahorro.
// derecho: hoy tiene derecho al trabajo, así que no ahorra.
export async function AhorroDelVehiculo({ vehiculo: v, puede, derecho }: { vehiculo: Vehiculo; puede: boolean; derecho: boolean }) {
  const supabase = await crearCliente();
  const [{ data, error }, habitual, primeras] = await Promise.all([supabase.rpc("ahorro_por_vehiculo", { p_vehiculo: v.id }), ahorroHabitual({ vehiculo: v.id }),
    supabase.rpc("ahorro_desde", { p_vehiculo: v.id })]);
  if (error?.code === "PGRST202") return null; // los minutos entre publicar el código y aplicar la migración
  if (error) throw new Error(`ahorro_por_vehiculo: ${error.message}`);
  if (primeras.error && primeras.error.code !== "PGRST202") throw new Error(`ahorro_desde: ${primeras.error.message}`);
  const saldos = data as Saldo[];
  const desde = (s: Saldo) => (primeras.data as PrimeraSemana[] | null)?.find((p) => p.persona_id === s.persona_id && p.vehiculo_id === s.vehiculo_id);
  const ahorra = v.modalidad === "hoja_ruta" && !v.baja_fecha && !derecho && v.titular_id !== null;
  if (!ahorra && saldos.length === 0) return null;
  return (
    <>
      <h2 className="sec">Ahorro</h2>
      {saldos.length === 0 ? <p className="hint">Sin ahorro registrado.</p> : <ul className="hint">
        {saldos.map((s) => <li key={`${s.persona_id}-${s.moneda}`}>{s.persona}{estadoDelVehiculo(s) && ` (${estadoDelVehiculo(s)})`}: <b className="num">{monto(s.saldo, s.moneda)}</b>{desde(s) && `. ${ahorraDesde(desde(s)!)}.`}</li>)}
      </ul>}
      {ahorra && habitual && <HabitualDeVehiculo persona={v.titular_id!} vehiculo={v.id} nombre={v.titular_nombre ?? "Titular"} placa={v.placa_actual ? formatearPlaca(v.placa_actual) : "Sin placa"} importe={habitual.get(v.id)} puede={puede} />}
    </>
  );
}
