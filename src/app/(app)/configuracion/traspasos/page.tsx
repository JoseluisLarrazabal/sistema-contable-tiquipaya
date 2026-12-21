import Link from "next/link";
import { FormAccion } from "@/components/form-accion";
import { guardarAhorroDolares, guardarTraspasos } from "../acciones";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { conceptos, cuentasImputables, reglas, series } from "../datos";
import { Pagina } from "../pagina";

export const metadata = { title: "Traspasos y ahorro en dólares" };

export default function Page() {
  return <Pagina titulo="Traspasos y ahorro en dólares" hijo={Traspasos} />;
}

async function Traspasos(rol: string) {
  const [todos, listaSeries, cuentas] = await Promise.all([conceptos(), series(), cuentasImputables()]);
  const activos = todos.filter((c) => c.naturaleza === "traspaso" && c.activo);
  const traspaso = activos[0];
  const ahorro = todos.find((c) => c.uso === "ahorro" && c.activo);
  const [reglasT, reglasA] = await Promise.all([traspaso ? reglas(traspaso.codigo) : [], ahorro ? reglas(ahorro.codigo) : []]);
  const diferencia = reglasT.find((l) => l.vigente && l.sentido === "salida" && l.moneda === null && l.importe === "diferencia_cambio")?.cuenta_codigo;
  const dolares = reglasA.find((l) => l.vigente && l.sentido === "entrada" && l.moneda === "USD" && l.lado === "haber")?.cuenta_codigo;
  const nombre = (codigo: string) => cuentas.find((c) => c.codigo === codigo)?.nombre;
  const deResultado = cuentas.filter((c) => c.moneda === "BOB" && !c.requiere_auxiliar && (c.clase === "ingreso" || c.clase === "gasto"));
  const deSocios = cuentas.filter((c) => c.moneda === "USD" && c.requiere_auxiliar && c.clase === "pasivo");
  const faltaSerie = !traspaso && !listaSeries.some((s) => s.codigo === "TR");

  const formTraspaso = (
    <FormAccion accion={guardarTraspasos} boton="Guardar cuenta de diferencia">
      <SelectorCuenta cuentas={deResultado} inicial={diferencia} />
    </FormAccion>
  );
  const formAhorro = (
    <FormAccion accion={guardarAhorroDolares} boton="Guardar cuenta del ahorro">
      <SelectorCuenta cuentas={deSocios} inicial={dolares} />
    </FormAccion>
  );

  return (
    <>
      <div className="caja">
        <h2 className="sec">Traspasos entre cajas y bancos</h2>
        <p className="hint">Al cambiar bolivianos por dólares, lo que se gane o se pierda frente a la tasa contable del día va a una sola cuenta de diferencia de cambio.</p>
        {activos.length > 1 ? (
          <p className="hint cfg-alerta">Hay más de un concepto de traspaso activo: deja solo uno en <Link href="/configuracion/conceptos" className="enlace">Conceptos</Link>.</p>
        ) : faltaSerie ? (
          <p className="hint">Antes hay que fijar el número inicial de la serie TR (Traspasos).{" "}
            {rol === "ADM" ? <Link href="/configuracion/series" className="enlace">Fijarlo en Series de recibos</Link> : "Lo hace Administración, en Series de recibos."}</p>
        ) : diferencia ? (
          <>
            <p>Configurado. Diferencia de cambio: <b className="num">{diferencia}</b> {nombre(diferencia)}.</p>
            <details className="acc"><summary>Cambiar la cuenta</summary>{formTraspaso}</details>
          </>
        ) : formTraspaso}
      </div>
      <div className="caja">
        <h2 className="sec">Ahorro en dólares</h2>
        <p className="hint">La cuenta del pasivo donde queda el ahorro en dólares de cada socio. El ahorro en bolivianos usa la suya, la del concepto.</p>
        {!ahorro ? (
          <p className="hint">Antes hay que crear el concepto del ahorro (uso «ahorro») en <Link href="/configuracion/conceptos" className="enlace">Conceptos</Link>.</p>
        ) : dolares ? (
          <>
            <p>Configurado: <b className="num">{dolares}</b> {nombre(dolares)}.</p>
            <details className="acc"><summary>Cambiar la cuenta</summary>{formAhorro}</details>
          </>
        ) : formAhorro}
      </div>
      <p className="hint">Las cuentas de banco se crean en <Link href="/configuracion/cajas" className="enlace">Cajas</Link> y la tasa del día en <Link href="/configuracion/cambio" className="enlace">Tipo de cambio</Link>.</p>
    </>
  );
}
