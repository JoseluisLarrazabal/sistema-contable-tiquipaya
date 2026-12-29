import { Icono } from "@/components/icono";
import type { Anual, AnualDebida } from "@/lib/cobro-vehiculo";
import { formatearBs } from "@/lib/dinero";

// Frecuencia anual (volquetas): un pago por gestión, de la más antigua a la más nueva. No hay nada que elegir: se cobra la primera que debe.
export function Gestiones({ anual, elegida }: { anual: Anual; elegida: AnualDebida | null }) {
  const primera = elegida;
  const resto = anual.debidas.filter((g) => g.gestion !== elegida?.gestion);
  return (
    <ul className="gest" aria-label="Gestiones">
      {anual.pagadas.map((g) => (
        <li key={g.gestion} className="gest-op paid"><span className="gest-anio num"><Icono nombre="check" />{g.gestion}</span><span className="gest-est">Pagada · recibo {g.recibo}</span></li>
      ))}
      {primera && (
        <li className={`gest-op${primera.estado === "falta" && primera.precio !== null && !primera.motivo ? " sel" : ""}`}>
          <span className="gest-anio num">{primera.gestion}</span>
          <span className="gest-est">
            {primera.motivo ? `No se cobra aquí: ${primera.motivo}`
              : primera.estado === "sin_datos" ? "Faltan los datos: los carga la contadora"
              : primera.estado === "revisar" ? "Pagó en parte con otra modalidad: Contabilidad la cobra volviendo a la modalidad anterior"
              : primera.precio === null ? "Falta el precio de esa gestión: lo carga la contadora"
              : `Se cobra ahora · ${formatearBs(primera.precio)}`}
          </span>
        </li>
      )}
      {resto.map((g) => (
        <li key={g.gestion} className="gest-op">
          <span className="gest-anio num">{g.gestion}</span>
          <span className="gest-est">{g.motivo?.startsWith("vehículo bloqueado") ? "Bloqueada" : g.gestion < primera!.gestion ? "Sigue pendiente" : "Se paga después"}{g.precio !== null && ` · ${formatearBs(g.precio)}`}</span>
        </li>
      ))}
      {anual.debidas.length === 0 && anual.pagadas.length === 0 && <li className="gest-op paid"><span className="gest-est">No debe ninguna gestión.</span></li>}
    </ul>
  );
}
