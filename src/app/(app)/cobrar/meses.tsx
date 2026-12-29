import { Icono } from "@/components/icono";
import { cuantas } from "@/lib/cobro-vehiculo";
import { formatearBs } from "@/lib/dinero";
import type { Mes, Semana } from "@/lib/semanas";

type Props = {
  ref: React.Ref<HTMLFieldSetElement>; meses: Mes[]; marcadas: Set<string>; precioDe: (s: Semana) => number; activas: boolean;
  alMarcar: (m: Mes) => void; onKeyDown: (e: React.KeyboardEvent) => void;
};

// Camioneta: una casilla por mes. precioDe: el de cada semana, en centavos. activas: se puede marcar ahora; si no (enviando, pendiente, cobrado) las
// casillas solo se deshabilitan y siguen diciendo lo mismo. Sin nada que cobrar quedan deshabilitadas.
export function MesesCamioneta({ ref, meses, marcadas, precioDe, activas, alMarcar, onKeyDown }: Props) {
  return (
    <>
      <fieldset className="meses" id="meses" ref={ref} onKeyDown={onKeyDown}>
        <legend className="sr-only">Meses que paga</legend>
        <ul>
          {meses.map((m, i) => {
            const n = m.libres.filter((s) => marcadas.has(s.lunes)).length;
            const todas = m.libres.length > 0 && n === m.libres.length;
            // Solo al último mes le pueden faltar semanas por adelantado; las demás que faltan no se deben.
            const incompleto = i === meses.length - 1 && !m.pasada && m.despues > 0 && `${m.semanas} de ${cuantas(m.total, "semanas")}; el resto se cobra más adelante`;
            const pagado = !incompleto && m.pagadas === m.semanas;
            const fijo = m.libres.length > 0 && m.libres.every((s) => s.exigida); // obligatorias: no se pueden quitar
            const bloqueadas = m.semanas - m.pagadas - m.libres.length;
            const detalle = pagado ? `${cuantas(m.semanas, "semanas")} · pagado`
              : [incompleto, m.libres.length > 0 && !(incompleto && m.libres.length === m.semanas) && `${cuantas(m.libres.length, "semanas")} por pagar`, m.pagadas > 0 && `${m.pagadas} ya ${m.pagadas === 1 ? "pagada" : "pagadas"}`,
                bloqueadas > 0 && `${bloqueadas} sin poder cobrar`, n > 0 && !todas && `${n} ${n === 1 ? "marcada" : "marcadas"}`, fijo && "obligatorio"].filter(Boolean).join(" · ");
            return (
              <li key={m.clave}>
                <label className={`mes-fila${todas ? " sel" : ""}${pagado ? " paid" : ""}`}>
                  {pagado ? <Icono nombre="check" /> : <input type="checkbox" checked={todas} disabled={!activas || !m.libres.length || fijo}
                    ref={(el) => { if (el) el.indeterminate = n > 0 && !todas; }} onChange={() => alMarcar(m)} />}
                  <b>{m.nombre}</b>
                  <span>{detalle}</span>
                  {m.libres.length > 0 && <span className="num">{formatearBs(m.libres.reduce((a, s) => a + precioDe(s), 0))}</span>}
                </label>
              </li>
            );
          })}
        </ul>
      </fieldset>
      <p className="hint"><kbd>Espacio</kbd> marca el mes, <kbd>M</kbd> marca el siguiente por pagar, <kbd>P</kbd> marca las semanas pendientes.</p>
    </>
  );
}
