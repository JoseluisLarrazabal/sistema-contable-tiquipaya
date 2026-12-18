import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { hoyIso } from "@/lib/fechas";
import { cerrarFondo, guardarFondo } from "../acciones";
import { fondos } from "../datos";
import { Pagina } from "../pagina";

export const metadata = { title: "Fondos" };

export default function Page() {
  return <Pagina titulo="Fondos" hijo={Fondos} />;
}

async function Fondos() {
  const lista = await fondos();
  const hoy = hoyIso();
  return (
    <>
      <div className="caja">
        <FormAccion accion={guardarFondo} boton="Crear fondo">
          <Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} />
          <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={80} />
          <Campo id="desde" name="desde" type="date" max={hoy} etiqueta="Vigente desde" ayuda="Si la dejas vacía, es hoy. No se puede cambiar después." />
        </FormAccion>
      </div>
      <h2 className="sec">Fondos</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay fondos.</p> : (
        <ul className="cfg-filas">{lista.map((f) => (
          <li key={f.id} className="cfg-fila">
            <div className="cfg-txt"><b>{f.codigo} · {f.nombre}</b>
              <span className="hint">Desde {f.vigente_desde}{f.vigente_hasta ? ` hasta ${f.vigente_hasta} (cerrado)` : ""}</span></div>
            {!f.vigente_hasta && (
              <details className="acc">
                <summary>Cerrar fondo</summary>
                <FormAccion accion={cerrarFondo} boton="Cerrar fondo">
                  <input type="hidden" name="fondo" value={f.id} />
                  <Campo id={`h${f.id}`} name="hasta" type="date" max={hoy} etiqueta="Cerrado el" ayuda="Si la dejas vacía, es hoy." />
                  <Campo id={`m${f.id}`} name="motivo" etiqueta="Motivo (obligatorio)" required maxLength={200} />
                </FormAccion>
              </details>
            )}
          </li>
        ))}</ul>
      )}
    </>
  );
}
