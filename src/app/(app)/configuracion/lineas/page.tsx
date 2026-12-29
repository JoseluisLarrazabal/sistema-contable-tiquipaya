import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { guardarLinea } from "../acciones";
import { lineas } from "../datos";
import { Pagina, Tabla } from "../pagina";

export const metadata = { title: "Líneas" };

export default function Page() {
  return <Pagina titulo="Líneas (categorías)" hijo={Lineas} />;
}

async function Lineas(rol: Rol) {
  const edita = escribe(rol);
  const lista = await lineas();
  return (
    <>
      {edita && (
        <div className="caja">
          <FormAccion accion={guardarLinea} boton="Guardar línea">
            <Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Si ya existe, se cambia su nombre." />
            <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={80} />
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Líneas</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay líneas.</p> : (
        <Tabla etiqueta="Líneas">
          <thead><tr><th>Código</th><th>Nombre</th></tr></thead>
          <tbody>{lista.map((l) => <tr key={l.id}><td>{l.codigo}</td><td>{l.nombre}</td></tr>)}</tbody>
        </Tabla>
      )}
    </>
  );
}
