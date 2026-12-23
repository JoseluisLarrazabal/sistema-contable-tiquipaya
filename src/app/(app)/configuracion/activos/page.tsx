import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { escribe } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { exigirLectura, type Categoria } from "../../contabilidad/activos/datos";
import { Pagina, Tabla } from "../pagina";
import { guardarActivoCategoria } from "./acciones";

export const metadata = { title: "Categorías de activos" };

export default function Page() {
  return (
    <Pagina
      titulo="Activos fijos: categorías"
      volver={{ href: "/configuracion", texto: "Configuración" }}
      hijo={async (rol) => <Categorias edita={escribe(rol)} />}
    />
  );
}

// Cada categoría dice si se deprecia y en cuántos años. La vida útil se escribe aquí, no en el código: la confirma la contadora.
// Los terrenos no se deprecian: la categoría TERRENO queda siempre sin vida útil.
async function Categorias({ edita }: { edita: boolean }) {
  const supabase = await crearCliente();
  const r = await supabase.rpc("activo_categorias");
  exigirLectura(r.error);
  const filas = (r.data ?? []) as Categoria[];
  return (
    <>
      <p className="hint">
        La vida útil de cada categoría la confirma la contadora: se escribe aquí y no va escrita en el código.
        Los terrenos no se deprecian, así que la categoría TERRENO queda siempre sin vida útil.
      </p>
      <Tabla etiqueta="Categorías de activos fijos">
        <thead>
          <tr>
            <th scope="col">Código</th>
            <th scope="col">Nombre</th>
            <th scope="col">¿Se deprecia?</th>
            <th scope="col" className="num">Vida útil (años)</th>
            <th scope="col" className="num">Activos</th>
          </tr>
        </thead>
        <tbody>
          {filas.length === 0 && <tr><td colSpan={5} className="vacio">Todavía no hay categorías.{edita && " Crea la primera con el formulario de abajo."}</td></tr>}
          {filas.map((c) => (
            <tr key={c.codigo}>
              <td>{c.codigo}</td>
              <td>{c.nombre}</td>
              <td>{c.deprecia ? "Sí" : "No"}</td>
              <td className="num">{c.vida_util_anios ?? "—"}</td>
              <td className="num">{c.en_uso}</td>
            </tr>
          ))}
        </tbody>
      </Tabla>
      {edita && (
        <FormAccion accion={guardarActivoCategoria} boton="Guardar categoría">
          <Campo id="codigo" name="codigo" etiqueta="Código" required maxLength={20} spellCheck={false} ayuda="Corto y sin espacios, como MAQ. Se usa en mayúsculas y no cambia. Con uno que ya existe, se corrige esa categoría." />
          <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={100} />
          <label className="lib-check">
            <input type="checkbox" name="deprecia" value="si" defaultChecked />Se deprecia
          </label>
          <Campo id="vida_util_anios" name="vida_util_anios" etiqueta="Vida útil (años)" inputMode="numeric" ayuda="De 1 a 100 años. Obligatoria si la categoría se deprecia; vacía si no." />
        </FormAccion>
      )}
    </>
  );
}
