import { Fragment } from "react";
import { escribe, type Rol } from "@/lib/menu";
import Link from "next/link";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { fijarDestinosCierre, guardarAhorroDolares, guardarCuentasArqueo, guardarCuentasCambio, guardarDelegadoSupervisor, guardarTraspasos } from "../acciones";
import { cuentasDeDiferencia } from "@/lib/obligaciones-entrada";
import { hoyIso } from "@/lib/fechas";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { cierreConfiguracion, conceptos, cuentasCambio, cuentasImputables, noEsDinero, fondos, reglas, series } from "../datos";
import { Pagina } from "../pagina";

export const metadata = { title: "Traspasos y ahorro en dólares" };

export default function Page() {
  return <Pagina titulo="Traspasos y ahorro en dólares" hijo={Traspasos} />;
}

async function Traspasos(rol: Rol) {
  const edita = escribe(rol);
  const [todos, listaSeries, cuentas, cierre, cambio, listaFondos] = await Promise.all([conceptos(), series(), cuentasImputables(), cierreConfiguracion(), cuentasCambio(), fondos()]);
  const activos = todos.filter((c) => c.naturaleza === "traspaso" && c.activo);
  const traspaso = activos[0];
  const ahorro = todos.find((c) => c.uso === "ahorro" && c.activo);
  const [reglasT, reglasA] = await Promise.all([traspaso ? reglas(traspaso.codigo) : [], ahorro ? reglas(ahorro.codigo) : []]);
  const diferencia = cuentasDeDiferencia(reglasT.filter((l) => l.vigente && l.sentido === "salida" && l.moneda === null), "destino");
  const dolares = reglasA.find((l) => l.vigente && l.sentido === "entrada" && l.moneda === "USD" && l.lado === "haber")?.cuenta_codigo;
  const nombre = (codigo: string) => cuentas.find((c) => c.codigo === codigo)?.nombre;
  const de = (clase: string) => cuentas.filter((c) => c.moneda === "BOB" && !c.requiere_auxiliar && c.clase === clase);
  const deAjuste = cuentas.filter((c) => c.moneda === "BOB" && !c.requiere_auxiliar && noEsDinero(c));
  const deSocios = cuentas.filter((c) => c.moneda === "USD" && c.requiere_auxiliar && c.clase === "pasivo");
  const faltaSerie = !traspaso && !listaSeries.some((s) => s.codigo === "TR");

  const abiertos = listaFondos.filter((x) => !x.vigente_hasta || x.vigente_hasta >= hoyIso());

  const formTraspaso = edita && (
    <FormAccion accion={guardarTraspasos} boton="Guardar cuentas de diferencia">
      <SelectorCuenta name="ganancia" etiqueta="Cuenta de ganancia al cambiar dólares" cuentas={de("ingreso")} inicial={diferencia?.ganancia} />
      <SelectorCuenta name="perdida" etiqueta="Cuenta de pérdida al cambiar dólares" cuentas={de("gasto")} inicial={diferencia?.perdida} />
    </FormAccion>
  );
  const formCambio = edita && (
    <FormAccion accion={guardarCuentasCambio} boton="Guardar cuentas del ajuste">
      <SelectorCuenta name="ganancia" etiqueta="Cuenta de ganancia del ajuste" cuentas={de("ingreso")} inicial={cambio.ganancia ?? undefined} />
      <SelectorCuenta name="perdida" etiqueta="Cuenta de pérdida del ajuste" cuentas={de("gasto")} inicial={cambio.perdida ?? undefined} />
      <div className="field"><label htmlFor="cambio-fondo">Fondo</label>
        <select key={cambio.fondo ?? ""} id="cambio-fondo" name="fondo" className="input" defaultValue={cambio.fondo ?? ""} required>
          <option value="">Elige el fondo</option>
          {abiertos.map((x) => <option key={x.codigo} value={x.codigo}>{x.nombre}</option>)}
        </select></div>
    </FormAccion>
  );
  const formAhorro = edita && (
    <FormAccion accion={guardarAhorroDolares} boton="Guardar cuenta del ahorro">
      <SelectorCuenta cuentas={deSocios} inicial={dolares} />
    </FormAccion>
  );

  return (
    <>
      <div className="caja">
        <h2 className="sec">Traspasos entre cajas y bancos</h2>
        <p className="hint">Al cambiar bolivianos por dólares, lo que se gane o se pierda frente a la tasa contable del día va a estas cuentas. Pasar dólares a otra caja propia, como la de custodia, no da ganancia ni pérdida.</p>
        {activos.length > 1 ? (
          <p className="hint cfg-alerta">Hay más de un concepto de traspaso activo: deja solo uno en <Link href="/configuracion/conceptos" className="enlace">Conceptos</Link>.</p>
        ) : faltaSerie ? (
          <p className="hint">Antes hay que fijar el número inicial de la serie TR (Traspasos).{" "}
            {edita ? <Link href="/configuracion/series" className="enlace">Fijarlo en Series de recibos</Link> : "Lo hacen Contabilidad o Administración, en Series de recibos."}</p>
        ) : diferencia ? (
          <>
            <p>Configurado. Ganancia: <b className="num">{diferencia.ganancia}</b> {nombre(diferencia.ganancia)}. Pérdida: <b className="num">{diferencia.perdida}</b> {nombre(diferencia.perdida)}.</p>
            {edita && <details className="acc"><summary>Cambiar las cuentas</summary>{formTraspaso}</details>}
          </>
        ) : formTraspaso || <p className="hint">Sin configurar todavía.</p>}
      </div>
      <div className="caja">
        <h2 className="sec">Ajuste por tipo de cambio</h2>
        <p className="hint">Al cerrar un mes o el año, los saldos en dólares se ponen al tipo de cambio de ese día. Aquí se elige a dónde va lo que se gana o se pierde. Se registra en <Link href="/contabilidad/cambio" className="enlace">Contabilidad, Ajuste por tipo de cambio</Link>.</p>
        {cambio.ganancia && cambio.perdida && cambio.fondo ? (
          <>
            <p>Configurado. Ganancia: <b className="num">{cambio.ganancia}</b> {nombre(cambio.ganancia)}. Pérdida: <b className="num">{cambio.perdida}</b> {nombre(cambio.perdida)}. Fondo: {listaFondos.find((x) => x.codigo === cambio.fondo)?.nombre ?? cambio.fondo}.</p>
            {edita && <details className="acc"><summary>Cambiar las cuentas</summary>{formCambio}</details>}
          </>
        ) : formCambio || <p className="hint">Sin configurar todavía.</p>}
      </div>
      <div className="caja">
        <h2 className="sec">Ahorro en dólares</h2>
        <p className="hint">La cuenta del pasivo donde queda el ahorro en dólares de cada socio. El ahorro en bolivianos usa la suya, la del concepto.</p>
        {!ahorro ? (
          <p className="hint">Antes hay que crear el concepto del ahorro (uso «ahorro») en <Link href="/configuracion/conceptos" className="enlace">Conceptos</Link>.</p>
        ) : dolares ? (
          <>
            <p>Configurado: <b className="num">{dolares}</b> {nombre(dolares)}.</p>
            {edita && <details className="acc"><summary>Cambiar la cuenta</summary>{formAhorro}</details>}
          </>
        ) : formAhorro || <p className="hint">Sin configurar todavía.</p>}
      </div>
      <div className="caja">
        <h2 className="sec">Cierre del día: a qué banco pasa cada caja</h2>
        <p className="hint">Al cerrar el día, el efectivo contado de cada caja pasa solo a este banco. Sin destino, se queda en la caja. Las cajas de ahorro solo pasan al banco de ahorros; si no se cuentan ese día, no pasan y no frenan el cierre. En época de devoluciones, déjalas en «Se queda en la caja».</p>
        {edita ? <FormAccion accion={fijarDestinosCierre} boton="Guardar pase a banco">
          {cierre.cajas.map((k) => (
            <div key={k.codigo} className="field"><label htmlFor={`destino-${k.codigo}`}>{k.nombre} ({k.moneda === "USD" ? "dólares" : "bolivianos"})</label>
              <select key={k.destino ?? ""} id={`destino-${k.codigo}`} name={`destino-${k.codigo}`} className="input" defaultValue={k.destino ?? ""}>
                <option value="">Se queda en la caja</option>
                {cierre.bancos.filter((b) => b.moneda === k.moneda && b.uso === (k.tipo === "ahorro" ? "ahorro" : "general")).map((b) => <option key={b.codigo} value={b.codigo}>{b.nombre}</option>)}
              </select></div>
          ))}
          <div className="field"><label htmlFor="sabado">El pase al banco y el fin de semana</label>
            <select key={String(cierre.salta_domingo)} id="sabado" name="sabado" className="input" defaultValue={cierre.salta_domingo ? "lunes" : "domingo"}>
              <option value="lunes">Sábado y domingo no: pasa el lunes</option>
              <option value="domingo">El día siguiente, aunque sea fin de semana</option>
            </select></div>
        </FormAccion> : <dl className="lines">
          {cierre.cajas.map((k) => (
            <Fragment key={k.codigo}><dt>{k.nombre} ({k.moneda === "USD" ? "dólares" : "bolivianos"})</dt>
              <dd>{cierre.bancos.find((b) => b.codigo === k.destino)?.nombre ?? "Se queda en la caja"}</dd></Fragment>
          ))}
          <dt>El pase al banco y el fin de semana</dt><dd>{cierre.salta_domingo ? "Sábado y domingo no: pasa el lunes" : "Al día siguiente"}</dd>
        </dl>}
        <p className="hint">Si ese día es feriado, el pase lleva la fecha del siguiente día hábil. Los feriados se cargan en <Link href="/configuracion/feriados" className="enlace">Feriados</Link>.</p>
      </div>
      <div className="caja">
        <h2 className="sec">Firma del delegado en los arqueos</h2>
        <p className="hint">Sale impreso como supervisor en los arqueos. Cada arqueo cerrado conserva el nombre que había al cerrarlo, o la línea en blanco. En la caja del delegado sale quien la tiene asignada.</p>
        {edita ? <FormAccion key={cierre.delegado_supervisor ?? ""} accion={guardarDelegadoSupervisor} boton="Guardar delegado" aviso>
          <Campo id="delegado" name="delegado" etiqueta="Nombre del delegado que supervisa los arqueos" maxLength={80} defaultValue={cierre.delegado_supervisor ?? ""} />
        </FormAccion> : <p>{cierre.delegado_supervisor ?? "Sin configurar: la línea queda en blanco."}</p>}
      </div>
      <div className="caja">
        <h2 className="sec">Cuentas del ajuste de arqueo</h2>
        <p className="hint">Dónde queda un faltante o un sobrante cuando se registra el ajuste.</p>
        <p>Faltantes: <b className="num">{cierre.faltante}</b> {nombre(cierre.faltante) ?? "(no está activa en el plan)"}. Sobrantes: <b className="num">{cierre.sobrante}</b> {nombre(cierre.sobrante) ?? "(no está activa en el plan)"}.</p>
        {edita && <details className="acc"><summary>Cambiar las cuentas</summary>
          <FormAccion accion={guardarCuentasArqueo} boton="Guardar cuentas del ajuste">
            <SelectorCuenta name="faltante" etiqueta="Cuenta de faltantes" cuentas={deAjuste} inicial={cierre.faltante} />
            <SelectorCuenta name="sobrante" etiqueta="Cuenta de sobrantes" cuentas={deAjuste} inicial={cierre.sobrante} />
          </FormAccion>
        </details>}
      </div>
      <p className="hint">Las cuentas de banco se crean en <Link href="/configuracion/cajas" className="enlace">Cajas</Link> y la tasa del día en <Link href="/configuracion/cambio" className="enlace">Tipo de cambio</Link>.</p>
    </>
  );
}
