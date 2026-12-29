import { hoyIso } from "@/lib/fechas";
import { agruparReglas } from "@/lib/conceptos";
import { concepto, fondos, reglas, tarifas } from "../configuracion/datos";
import { guardarPrecio } from "../configuracion/conceptos/acciones";
import { FormPrecio } from "../configuracion/conceptos/form-precio";
import type { Material } from "./datos";

// El mismo formulario de Configuración, Conceptos, dentro de la ficha del artículo.
export async function Precio({ articulo }: { articulo: Material }) {
  const hoy = hoyIso();
  const [precios, lineas, fnd, c] = await Promise.all([tarifas(articulo.codigo), reglas(articulo.codigo), fondos(), concepto(articulo.codigo)]);
  if (!c) return null;
  return (
    <details className="acc">
      <summary>Cambiar precio</summary>
      <FormPrecio accion={guardarPrecio} concepto={c.codigo} naturaleza={c.naturaleza} hoy={hoy} precioInicial={articulo.precio === null ? "" : String(articulo.precio).replace(".", ",")}
        fondos={fnd.filter((f) => f.vigente_desde <= hoy && (!f.vigente_hasta || f.vigente_hasta >= hoy)).map((f) => ({ codigo: f.codigo, nombre: f.nombre }))}
        reglas={agruparReglas(lineas)} precios={precios} pideConfirmar={c.precio_estable && precios.length > 0} ayudaFecha="Las ventas ya hechas no cambian." />
    </details>
  );
}
