import { FormAccion } from "@/components/form-accion";
import { enGrupos, faltaCategoria, VIDAS_REFERENCIA } from "@/lib/activos";
import { escribe } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { exigirLectura, leerConfiguracion, type Categoria } from "../../contabilidad/activos/datos";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { Pagina, Tabla } from "../pagina";
import { guardarCuentasActivos } from "./acciones";
import { FormCategoria } from "./form-categoria";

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

// La vida útil se cambia aquí; las iniciales las puso la migración 20270210350000 con la tabla del D.S. 24051.
async function Categorias({ edita }: { edita: boolean }) {
  const supabase = await crearCliente();
  const r = await supabase.rpc("activo_categorias");
  exigirLectura(r.error);
  const filas = (r.data ?? []) as Categoria[];
  const conf = edita ? await leerConfiguracion(supabase) : null;
  return (
    <>
      <p className="hint">
        Las vidas útiles iniciales salen del D.S. 24051; la contadora puede cambiarlas, y también elige el fondo. Mientras a una le falte algo, dice «Falta completar»: sin vida útil sus activos no se calculan, y sin fondo no se registra la depreciación de ninguno.
        Los terrenos y las obras en curso no se deprecian.
      </p>
      <Tabla etiqueta="Categorías de activos fijos" ancha>
        <thead>
          <tr>
            <th scope="col">Código</th>
            <th scope="col">Nombre</th>
            <th scope="col">¿Se deprecia?</th>
            <th scope="col" className="num">Vida útil (años)</th>
            <th scope="col">Cuentas: activo, gasto y acumulada</th>
            <th scope="col">Fondo</th>
            <th scope="col" className="num">Activos</th>
            <th scope="col">Estado</th>
          </tr>
        </thead>
        {filas.length === 0 && <tbody><tr><td colSpan={8} className="vacio">Todavía no hay categorías.{edita && " Crea la primera con el formulario de abajo."}</td></tr></tbody>}
        {enGrupos(filas).map((g) => (
          <tbody key={g.grupo}>
            <tr><th scope="rowgroup" colSpan={8}>{g.grupo}</th></tr>
            {g.categorias.map((c) => ({ ...c, falta: faltaCategoria(c) })).map((c) => (
              <tr key={c.codigo}>
                <td>{c.codigo}</td>
                <td>{c.nombre}</td>
                <td>{c.deprecia ? "Sí" : "No"}</td>
                <td className="num">{c.vida_util_anios ?? "—"}</td>
                <td>{[c.cuenta_activo, c.cuenta_gasto, c.cuenta_acumulada].filter(Boolean).join(", ") || "Sin elegir"}</td>
                <td>{c.fondo ?? "—"}</td>
                <td className="num">{c.en_uso}</td>
                <td>{c.falta.length > 0 ? <><b>Falta completar:</b> {c.falta.join(", ")}</> : "Completa"}</td>
              </tr>
            ))}
          </tbody>
        ))}
      </Tabla>
      <details className="acc">
        <summary>Vidas útiles del D.S. 24051</summary>
        <p className="hint">De referencia, para los bienes que no tienen la vida de su categoría: se escribe en «Vida útil propia», en la ficha del activo. Los terrenos no se deprecian.</p>
        <Tabla etiqueta="Vidas útiles del D.S. 24051">
          <thead><tr><th scope="col">Bien</th><th scope="col" className="num">Vida útil</th><th scope="col" className="num">Por año</th></tr></thead>
          <tbody>
            {VIDAS_REFERENCIA.map(([bien, anios]) => (
              <tr key={bien}><td>{bien}</td><td className="num">{anios} años</td><td className="num">{(100 / anios).toLocaleString("es-BO")} %</td></tr>
            ))}
          </tbody>
        </Tabla>
      </details>
      {conf && (
        <>
          {filas.map((c) => (
            <details key={c.codigo} className="acc">
              <summary>Cambiar {c.nombre}</summary>
              <FormCategoria c={c} conf={conf} />
            </details>
          ))}
          <h2 className="sec">Nueva categoría</h2>
          <FormCategoria c={null} conf={conf} />
          <h2 className="sec">Venta, baja y deterioro de activos</h2>
          <p className="hint">Al vender un activo, lo cobrado entra a la cuenta de ganancia y de ahí se descuenta lo que el activo todavía valía. Si no alcanza, o si no se vendió, la diferencia va a la de pérdida. El deterioro de un bien va a su cuenta de gasto contra la de deterioro acumulado.</p>
          <FormAccion key={`${conf.ganancia}|${conf.perdida}|${conf.deterioro}|${conf.deterioro_acumulado}`} accion={guardarCuentasActivos} boton="Guardar cuentas" secundario>
            <SelectorCuenta name="ganancia" etiqueta="Ganancia por venta de activos" cuentas={conf.cuentas.filter((x) => x.para === "ingreso")} inicial={conf.ganancia} />
            <SelectorCuenta name="perdida" etiqueta="Pérdida por baja de activos" cuentas={conf.cuentas.filter((x) => x.para === "gasto")} inicial={conf.perdida} />
            <SelectorCuenta name="deterioro" etiqueta="Gasto por deterioro" cuentas={conf.cuentas.filter((x) => x.para === "gasto")} inicial={conf.deterioro} />
            <SelectorCuenta name="deterioro_acumulado" etiqueta="Deterioro acumulado" cuentas={conf.cuentas.filter((x) => x.para === "acumulada")} inicial={conf.deterioro_acumulado} />
          </FormAccion>
        </>
      )}
    </>
  );
}
