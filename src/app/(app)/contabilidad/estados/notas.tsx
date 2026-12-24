"use client";

import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { guardarNota, quitarNota } from "./acciones";

export type Nota = { id: string; numero: number; estado: keyof typeof ESTADOS; titulo: string; texto: string };
const ESTADOS = { general: "Todos los estados", balance: "Balance General", resultados: "Estado de Resultados", flujo: "Flujo de Efectivo", patrimonio: "Cambios en el Patrimonio" };

function Formulario({ gestion, nota }: { gestion: string; nota?: Nota }) {
  const id = (k: string) => `nota-${nota?.id ?? "nueva"}-${k}`;
  return (
    <FormAccion key={nota ? `${nota.estado}|${nota.titulo}|${nota.texto}` : "nueva"} accion={guardarNota} boton={nota ? "Guardar la nota" : "Agregar la nota"} aviso>
      <input type="hidden" name="gestion" value={gestion} />
      {nota && <input type="hidden" name="id" value={nota.id} />}
      <Campo id={id("titulo")} name="titulo" etiqueta="Título" required maxLength={150} defaultValue={nota?.titulo} />
      <div className="field">
        <label htmlFor={id("estado")}>A qué estado corresponde</label>
        <select id={id("estado")} name="estado" className="input" defaultValue={nota?.estado ?? "general"}>
          {Object.entries(ESTADOS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
      </div>
      <div className="field frm-todo">
        <label htmlFor={id("texto")}>Texto</label>
        <textarea id={id("texto")} name="texto" className="input eg-glosa" rows={8} required maxLength={6000} defaultValue={nota?.texto} />
      </div>
    </FormAccion>
  );
}

export function Notas({ gestion, notas }: { gestion: string; notas: Nota[] }) {
  return (
    <>
      {notas.length === 0 && <p className="rep-vacio">Todavía no hay notas de la gestión {gestion}.</p>}
      {notas.map((n) => (
        <section key={n.id} className="ef-una-nota" aria-labelledby={`nota-${n.id}`}>
          <h3 id={`nota-${n.id}`}>Nota {n.numero}. {n.titulo}</h3>
          <p className="hint">{ESTADOS[n.estado]}</p>
          <p className="ef-texto">{n.texto}</p>
          <details className="acc">
            <summary>Cambiar la nota {n.numero}</summary>
            <Formulario gestion={gestion} nota={n} />
          </details>
          <details className="acc">
            <summary>Quitar la nota {n.numero}</summary>
            <p>Se borra el texto y las demás notas se numeran de nuevo.</p>
            <FormAccion accion={quitarNota} boton="Sí, quitar la nota" aviso secundario><input type="hidden" name="id" value={n.id} /></FormAccion>
          </details>
        </section>
      ))}
      <details className="acc">
        <summary>Agregar una nota</summary>
        <Formulario gestion={gestion} />
      </details>
    </>
  );
}
