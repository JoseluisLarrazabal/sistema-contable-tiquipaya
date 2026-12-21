import { Icono } from "@/components/icono";
import type { Gestion } from "@/lib/cobro-vehiculo";

// Frecuencia anual (volquetas): un pago por gestión, la en curso o la siguiente. La pagada no se vuelve a elegir.
export function Gestiones({ gestiones, elegida, activa, bloqueado, alElegir }: { gestiones: Gestion[]; elegida: number | null; activa: boolean; bloqueado: boolean; alElegir: (g: number) => void }) {
  const primera = gestiones.find((g) => g.recibo === null)?.gestion;
  return (
    <div className="gest" role="group" aria-labelledby="weeks-h">
      {gestiones.map((g) => {
        const pagada = g.recibo !== null;
        const marcada = elegida === g.gestion;
        const off = !activa || pagada;
        return (
          <button key={g.gestion} type="button" disabled={bloqueado} tabIndex={g.gestion === (primera ?? gestiones[0]?.gestion) ? 0 : -1}
            className={["gest-op", pagada ? "paid" : "pend", marcada && "sel", off && "off"].filter(Boolean).join(" ")}
            aria-pressed={pagada ? undefined : marcada} aria-disabled={off || undefined}
            aria-label={`Gestión ${g.gestion}${pagada ? `, pagada, recibo ${g.recibo}` : ""}`} onClick={() => !off && alElegir(g.gestion)}>
            <span className="gest-anio num">{pagada && <Icono nombre="check" />}{g.gestion}</span>
            <span className="gest-est">{pagada ? `Pagada · recibo ${g.recibo}` : marcada ? "Se cobra ahora" : "Sin pagar"}</span>
          </button>
        );
      })}
    </div>
  );
}
