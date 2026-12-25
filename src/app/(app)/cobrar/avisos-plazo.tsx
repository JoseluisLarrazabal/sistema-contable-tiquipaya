import Link from "next/link";
import { Icono } from "@/components/icono";
import { avisosDePlazo, type Plazos } from "@/lib/plazos";
import { rutaKardex } from "@/lib/kardex";
import type { Rol } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";

// Para la contadora y la auxiliar (SIS-152), en la pantalla donde empiezan el día. Si la lectura falla, se cobra igual.
export async function AvisosPlazo({ rol }: { rol: Rol }) {
  const { data, error } = await (await crearCliente()).rpc("avisos_plazo");
  if (error) {
    console.error(`avisos_plazo: ${error.code ?? ""} ${error.message}`);
    return null;
  }
  const plazos = data as Plazos;
  const avisos = avisosDePlazo(plazos);
  if (avisos.length === 0) return null;
  return (
    <div className="niv">
      <Icono nombre="triangle-alert" />
      <div>
        {avisos.map((a) => <b key={a}>{a}</b>)}
        {plazos.canaston && <span>Al elegir un vehículo se ve cuántas semanas pagó y cuántas le faltan.{rol === "CON" && <> <Link className="enlace" href={rutaKardex({ vista: "canaston", gestion: plazos.canaston.gestion })}>Ver quiénes no llegan</Link></>}</span>}
      </div>
    </div>
  );
}
