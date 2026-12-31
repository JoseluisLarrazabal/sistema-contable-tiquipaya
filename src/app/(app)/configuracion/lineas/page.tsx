import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { Fragment } from "react";
import { guardarLinea } from "../acciones";
import { lineas } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { Editando, Editar, Fijo } from "../editar";

export const metadata = { title: "Categorías" };

export default function Page({ searchParams }: PageProps<"/configuracion/lineas">) {
  return <Pagina titulo="Categorías" hijo={Lineas} searchParams={searchParams} />;
}

async function Lineas(rol: Rol, editar?: string) {
  const edita = escribe(rol);
  const lista = await lineas();
  const ed = edita ? lista.find((l) => l.codigo === editar) : undefined;
  return (
    <>
      {edita && (
        <div className="caja" id="editar">
          {ed && <Editando ruta="/configuracion/lineas" que="la categoría" nombre={ed.nombre} />}
          <FormAccion key={ed?.codigo ?? ""} accion={guardarLinea} boton={ed ? "Guardar cambios" : "Guardar categoría"}>
            <Fragment key={JSON.stringify(ed)}>
              {ed ? <Fijo etiqueta="Código" name="codigo" valor={ed.codigo} />
                : <Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Si ya existe, se cambia su nombre." />}
              <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={80} defaultValue={ed?.nombre} autoFocus={!!ed} />
            </Fragment>
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Categorías</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay categorías.</p> : (
        <Tabla etiqueta="Categorías" apilada>
          <thead><tr><th>Código</th><th>Nombre</th>{edita && <th><span className="sr-only">Acciones</span></th>}</tr></thead>
          <tbody>{lista.map((l) => <tr key={l.id}><td>{l.codigo}</td><td>{l.nombre}</td>{edita && <td><Editar ruta="/configuracion/lineas" codigo={l.codigo} nombre={l.nombre} /></td>}</tr>)}</tbody>
        </Tabla>
      )}
    </>
  );
}
