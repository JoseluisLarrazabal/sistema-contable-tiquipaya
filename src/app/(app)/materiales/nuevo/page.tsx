import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { Pagina } from "../../configuracion/pagina";
import { SelectorCuenta } from "../../configuracion/conceptos/selector-cuenta";
import { cuentasImputables, noEsDinero, fondos } from "../../configuracion/datos";
import { hoyIso } from "@/lib/fechas";
import { crearArticulo } from "../acciones";
import { CampoUnidad } from "../unidad";
import { CampoTipo } from "../tipo";
import { exigirLectura, tiposParaElegir, type Material } from "../datos";
import { crearCliente } from "@/lib/supabase/server";

export const metadata = { title: "Nuevo artículo" };

export default function Page() {
  return <Pagina titulo="Nuevo artículo" roles={["CON"]} volver={{ href: "/materiales", texto: "Materiales" }} hijo={async () => <Formulario />} />;
}

async function Formulario() {
  const hoy = hoyIso();
  const [cuentas, lista, m] = await Promise.all([cuentasImputables(), fondos(), crearCliente().then((s) => s.rpc("materiales"))]);
  exigirLectura(m.error);
  const de = (clase: string) => cuentas.filter((c) => c.clase === clase && noEsDinero(c) && c.moneda === "BOB" && !c.requiere_auxiliar);
  return (
    <FormAccion accion={crearArticulo} boton="Crear artículo">
      <Campo id="codigo" name="codigo" etiqueta="Código" required maxLength={20} spellCheck={false} ayuda="Corto y sin espacios, como PANTER. No se cambia después." />
      <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={100} ayuda="Como saldrá en el recibo." />
      <Campo id="precio" name="precio" etiqueta="Precio de venta (Bs)" required inputMode="decimal" ayuda="Lo que paga el socio. Rige desde hoy." />
      <CampoUnidad />
      <CampoTipo tipos={tiposParaElegir(m.data as Material[])} />
      <Campo id="minimo" name="minimo" etiqueta="Stock mínimo (opcional)" inputMode="numeric" maxLength={6} ayuda="Avisa cuando queden menos." />
      <div className="field">
        <label htmlFor="fondo">Fondo</label>
        <select id="fondo" name="fondo" className="input" defaultValue="">
          <option value="">Sin fondo</option>
          {lista.filter((x) => x.vigente_desde <= hoy && (!x.vigente_hasta || x.vigente_hasta >= hoy)).map((x) => <option key={x.codigo} value={x.codigo}>{x.nombre}</option>)}
        </select>
      </div>
      <SelectorCuenta name="cuenta_inventario" etiqueta="Cuenta de inventario" cuentas={de("activo")} grupo="11301" />
      <SelectorCuenta name="cuenta_venta" etiqueta="Cuenta del ingreso por venta" cuentas={de("ingreso")} grupo="41401" />
      <SelectorCuenta name="cuenta_costo" etiqueta="Cuenta del costo de ventas" cuentas={de("gasto")} grupo="51101" />
      <p className="hint frm-todo">Las listas empiezan por las cuentas de materiales; escribe el código o el nombre para buscar otra. La cuenta de inventario tiene que estar sin usar, o ser la de otro artículo: desde ahora solo se mueve al comprar, vender, ajustar o anular. El artículo nace con stock 0: después cárgalo con «Existencia inicial» o «Comprar».</p>
    </FormAccion>
  );
}
