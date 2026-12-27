"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { mesTexto, opcionesDeuda, type Linea, type Planilla } from "@/lib/planilla";
import { dinero } from "@/lib/reportes";
import { guardarAguinaldo, guardarLinea } from "../acciones";

type FilaN = { k: number; concepto: string; importe: string; deuda: string };

// Los días y los ingresos o descuentos de una persona. Los porcentajes los calcula la base y no se escriben aquí.
export function EditarLinea({ planilla, l, conceptos }: { planilla: string; l: Linea; conceptos: Planilla["conceptos"] }) {
  const id = l.trabajador_id;
  return (
    <FormAccion accion={guardarLinea} boton="Guardar" aviso secundario>
      <input type="hidden" name="planilla" value={planilla} />
      <input type="hidden" name="trabajador" value={id} />
      <input type="hidden" name="nombre" value={l.resultado.nombre} />
      <Campo id={`dias-${id}`} name="dias" etiqueta="Días trabajados" inputMode="numeric" defaultValue={l.dias ?? ""} ayuda={`Vacío: los calcula el sistema con las fechas de ingreso y retiro (ahora, ${l.resultado.dias}). El mes completo son 30.`} />
      <Novedades id={id} l={l} conceptos={conceptos} />
    </FormAccion>
  );
}

// El promedio sale de las planillas aprobadas; se escribe a mano solo si todavía no hay tres meses.
export function EditarAguinaldo({ planilla, l }: { planilla: string; l: Linea }) {
  const id = l.trabajador_id, meses = l.resultado.meses ?? [];
  return (
    <FormAccion accion={guardarAguinaldo} boton="Guardar" aviso secundario>
      <input type="hidden" name="planilla" value={planilla} />
      <input type="hidden" name="trabajador" value={id} />
      <input type="hidden" name="nombre" value={l.resultado.nombre} />
      {meses.length > 0 && <p className="hint frm-todo">Planillas encontradas: {meses.map((m) => `${mesTexto(m.mes)}, Bs ${dinero(m.ganado)}`).join("; ")}.</p>}
      <Campo id={`dias-${id}`} name="dias" etiqueta="Días trabajados en el año" inputMode="numeric" defaultValue={l.dias ?? ""} ayuda={`Vacío: los calcula el sistema desde el ingreso (ahora, ${l.resultado.dias}). El año completo son 360.`} />
      <Campo id={`prom-${id}`} name="promedio" etiqueta="Promedio Bs" inputMode="decimal" defaultValue={l.promedio ? String(l.promedio).replace(".", ",") : ""} ayuda="Vacío: el de los tres últimos meses completos aprobados." />
      <Campo id={`mot-${id}`} name="motivo" etiqueta="De dónde sale el promedio" maxLength={200} defaultValue={l.promedio_motivo ?? ""} ayuda="Solo si lo escribiste." />
    </FormAccion>
  );
}

function Novedades({ id, l, conceptos }: { id: string; l: Linea; conceptos: Planilla["conceptos"] }) {
  const [filas, setFilas] = useState<FilaN[]>(() => (l.novedades ?? []).map((n, k) => ({ k, concepto: n.concepto, importe: String(n.importe).replace(".", ","), deuda: n.obligacion_id ?? "" })));
  const [siguiente, setSiguiente] = useState(filas.length);
  const cambiar = (k: number, x: Partial<FilaN>) => setFilas((fs) => fs.map((f) => (f.k === k ? { ...f, ...x } : f)));
  const esDescuento = (codigo: string) => conceptos.find((c) => c.codigo === codigo)?.clase === "descuento";
  const deudas = l.deudas ?? [];
  if (conceptos.length === 0 && filas.length === 0) return <p className="hint frm-todo">No hay conceptos de importe fijo para agregar ingresos o descuentos.</p>;
  return (
    <>
      {filas.map((f, i) => (
        <div key={f.k} className="pla-nov" role="group" aria-label={`Ingreso o descuento ${i + 1}`}>
          <div className="field">
            <label htmlFor={`con-${id}-${f.k}`}>Ingreso o descuento</label>
            <select id={`con-${id}-${f.k}`} name="concepto" className="input" value={f.concepto} onChange={(e) => cambiar(f.k, { concepto: e.target.value, deuda: "" })}>
              <option value="">Elige</option>
              {f.concepto && !conceptos.some((c) => c.codigo === f.concepto) && <option value={f.concepto}>{f.concepto} (ya no se usa: quita esta fila)</option>}
              {(["ingreso", "descuento"] as const).map((clase) => (
                <optgroup key={clase} label={clase === "ingreso" ? "Suma" : "Descuenta"}>
                  {conceptos.filter((c) => c.clase === clase).map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}
                </optgroup>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor={`imp-${id}-${f.k}`}>Importe Bs</label>
            <input id={`imp-${id}-${f.k}`} name="importe" className="input num" inputMode="decimal" autoComplete="off" value={f.importe} onChange={(e) => cambiar(f.k, { importe: e.target.value })} />
          </div>
          {/* La columna viaja siempre, aunque no se use: el servidor empareja las filas por posición. */}
          {f.deuda || (esDescuento(f.concepto) && deudas.length > 0) ? (
            <div className="field">
              <label htmlFor={`deu-${id}-${f.k}`}>Baja una deuda</label>
              <select id={`deu-${id}-${f.k}`} name="deuda" className="input" value={f.deuda} onChange={(e) => cambiar(f.k, { deuda: e.target.value })}>
                <option value="">Ninguna</option>
                {opcionesDeuda(deudas, l.novedades?.[f.k]?.obligacion_id ?? "").map((d) => <option key={d.id} value={d.id}>{d.texto}</option>)}
              </select>
            </div>
          ) : <input type="hidden" name="deuda" value="" />}
          <button type="button" className="btn" aria-label={`Quitar el ingreso o descuento ${i + 1}`} onClick={() => setFilas((fs) => fs.filter((x) => x.k !== f.k))}>Quitar</button>
        </div>
      ))}
      <div className="frm-todo" data-campo="novedades" tabIndex={-1}>
        <button type="button" className="enlace" onClick={() => { setFilas((fs) => [...fs, { k: siguiente, concepto: "", importe: "", deuda: "" }]); setSiguiente(siguiente + 1); }}>Agregar un ingreso o descuento</button>
        <ErrorCampo name="novedades" />
      </div>
    </>
  );
}
