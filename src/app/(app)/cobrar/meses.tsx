import { Icono } from "@/components/icono";
import { cuantas } from "@/lib/cobro-vehiculo";
import { formatearBs } from "@/lib/dinero";
import type { Mes } from "@/lib/semanas";

type Props = {
  ref: React.Ref<HTMLFieldSetElement>; meses: Mes[]; marcadas: Set<string>; precio: number; bloqueado: boolean;
  alMarcar: (m: Mes) => void; onKeyDown: (e: React.KeyboardEvent) => void;
};

// Camioneta: una casilla por mes. precio: por semana, en centavos. Las casillas sin nada que cobrar quedan deshabilitadas.
export function MesesCamioneta({ ref, meses, marcadas, precio, bloqueado, alMarcar, onKeyDown }: Props) {
  return (
    <>
      <fieldset className="meses" id="meses" ref={ref} onKeyDown={onKeyDown}>
        <legend className="sr-only">Meses que paga</legend>
        <ul>
          {meses.map((m) => {
            const n = m.libres.filter((s) => marcadas.has(s.lunes)).length;
            const todas = m.libres.length > 0 && n === m.libres.length;
            const pagado = m.pagadas === m.semanas;
            const fijo = m.libres.length > 0 && m.libres.every((s) => s.exigida); // obligatorias: no se pueden quitar
            const bloqueadas = m.semanas - m.pagadas - m.libres.length;
            const detalle = pagado ? `${cuantas(m.semanas, "semanas")} · pagado`
              : [m.libres.length > 0 && `${cuantas(m.libres.length, "semanas")} por pagar`, m.pagadas > 0 && `${m.pagadas} ya ${m.pagadas === 1 ? "pagada" : "pagadas"}`,
                bloqueadas > 0 && `${bloqueadas} sin poder cobrar`, n > 0 && !todas && `${n} ${n === 1 ? "marcada" : "marcadas"}`, fijo && "obligatorio"].filter(Boolean).join(" · ");
            return (
              <li key={m.clave}>
                <label className={`mes-fila${todas ? " sel" : ""}${pagado ? " paid" : ""}`}>
                  {pagado ? <Icono nombre="check" /> : <input type="checkbox" checked={todas} disabled={bloqueado || !m.libres.length || fijo}
                    ref={(el) => { if (el) el.indeterminate = n > 0 && !todas; }} onChange={() => alMarcar(m)} />}
                  <b>{m.nombre}</b>
                  <span>{detalle}</span>
                  {m.libres.length > 0 && <span className="num">{formatearBs(m.libres.length * precio)}</span>}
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
