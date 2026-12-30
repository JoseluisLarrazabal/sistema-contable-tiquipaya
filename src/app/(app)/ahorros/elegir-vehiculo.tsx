"use client";

import { useState } from "react";
import { CajaBusqueda } from "@/components/caja-busqueda";
import type { Fila } from "@/lib/buscar";
import { vehiculoElegido, type VehiculoElegido } from "@/lib/tesoreria-entrada";
import { soloElUltimo } from "@/lib/ultimo-pedido";
import { titularDelVehiculo } from "./acciones";

// El buscador de siempre, donde solo se puede elegir la fila de un vehículo que ahorra. elegido: lo que se muestra bajo el campo.
// Al corregir un depósito (correccion: su fecha), el nombre es el del titular de ese día y no el de hoy.
export function ElegirVehiculo({ etiqueta, correccion, elegido, errorId, alElegir }: {
  etiqueta: string; correccion?: string; elegido?: string; errorId?: string; alElegir: (v: VehiculoElegido | null) => void;
}) {
  const admite = correccion ? "cualquiera" : "hoy";
  const [aviso, setAviso] = useState<{ error: boolean; texto: string } | null>(null);
  const [ultimo] = useState(soloElUltimo);

  async function elegir(x: Fila) {
    const fila = vehiculoElegido(x, admite);
    setAviso(fila ? null : { error: true, texto: admite === "cualquiera" ? "Ahí no hay vehículo: elige la fila de un vehículo." : "Ahí no se ahorra: elige la fila de un vehículo de hoja de ruta en servicio." });
    if (!fila || !correccion) { void ultimo(async () => null); return alElegir(fila); }
    alElegir(null);
    setAviso({ error: false, texto: "Buscando quién era el titular…" });
    const r = await ultimo(() => titularDelVehiculo(fila.vehiculo_id, correccion).catch(() => ({ ok: false as const })));
    if (!r) return;
    const t = r.v.ok ? r.v.titular : null;
    if (!t) {
      return setAviso({ error: true, texto: !r.v.ok ? "No se pudo leer el titular. Vuelve a elegir el vehículo." : "Ese día el vehículo no tenía titular: elige otro." });
    }
    setAviso(null);
    alElegir(vehiculoElegido({ ...x, persona_id: t.persona_id, nombre: t.nombre, persona_codigo: t.codigo }, admite));
  }

  return (
    <>
      <CajaBusqueda etiqueta={etiqueta} placeholder="Placa, nombre, documento o código" errorId={errorId}
        alElegir={(x) => void elegir(x)}
        alEditar={() => { void ultimo(async () => null); setAviso(null); alElegir(null); }} />
      <p className={aviso?.error ? "err" : "hint"} role="status">{aviso?.texto ?? elegido ?? (errorId ? "" : "Elige el vehículo de la lista.")}{/* con error, lo dice el aviso del formulario */}</p>
    </>
  );
}
