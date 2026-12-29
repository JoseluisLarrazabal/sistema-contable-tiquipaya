import { escribe, type Rol } from "@/lib/menu";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { FormAccion } from "@/components/form-accion";
import { cuentasDeDiferencia, TIPOS, type Tipo } from "@/lib/obligaciones-entrada";
import { desmarcarCuentaDeuda, guardarDeudas, marcarCuentaDeuda } from "../acciones";
import { SelectorCuenta } from "../conceptos/selector-cuenta";
import { conceptos, cuentasDeuda, cuentasImputables, noEsDinero, reglas, series } from "../datos";
import { Pagina, Tabla } from "../pagina";

export const metadata = { title: "Cuentas por cobrar y por pagar" };

export default function Page() {
  return <Pagina titulo="Cuentas por cobrar y por pagar" hijo={Deudas} />;
}

async function Deudas(rol: Rol) {
  const edita = escribe(rol);
  const [marcadas, cuentas, todos, listaSeries] = await Promise.all([cuentasDeuda(), cuentasImputables(), conceptos(), series()]);
  const entrada = todos.find((c) => c.uso === "deuda_entrada");
  const salida = todos.find((c) => c.uso === "deuda_salida");
  const [rEntrada, rSalida] = await Promise.all([entrada ? reglas(entrada.codigo) : [], salida ? reglas(salida.codigo) : []]);
  const dif = (ls: typeof rEntrada, sentido: "entrada" | "salida") => cuentasDeDiferencia(ls.filter((l) => l.vigente && l.sentido === sentido && l.moneda === null));
  const a = dif(rEntrada, "entrada"), b = dif(rSalida, "salida");
  const listo = !!entrada?.activo && !!salida?.activo && !!a && !!b && a.ganancia === b.ganancia && a.perdida === b.perdida;
  const inactivo = [entrada, salida].find((c) => c && !c.activo);
  const sinSerie = [!entrada && "RC", !salida && "EG"].filter((s): s is string => !!s && !listaSeries.some((x) => x.codigo === s));
  const libres = cuentas.filter((c) => !marcadas.some((m) => m.cuenta_codigo === c.codigo));
  const deResultado = (clase: string) => libres.filter((c) => c.moneda === "BOB" && !c.requiere_auxiliar && c.clase === clase);
  const nombre = (codigo: string) => cuentas.find((c) => c.codigo === codigo)?.nombre;

  const formConceptos = edita && (
    <FormAccion accion={guardarDeudas} boton="Guardar cuentas de diferencia">
      <SelectorCuenta name="ganancia" etiqueta="Cuenta de ganancia por diferencia de cambio" cuentas={deResultado("ingreso")} inicial={a?.ganancia ?? b?.ganancia} />
      <SelectorCuenta name="perdida" etiqueta="Cuenta de pérdida por diferencia de cambio" cuentas={deResultado("gasto")} inicial={a?.perdida ?? b?.perdida} />
    </FormAccion>
  );
  const formMarcar = (tipo: Tipo, clase: "activo" | "pasivo") => (
    <FormAccion accion={marcarCuentaDeuda} boton={`Marcar como «${TIPOS[tipo].titulo.toLowerCase()}»`} aviso>
      <input type="hidden" name="tipo" value={tipo} />
      <SelectorCuenta etiqueta={`Cuenta ${TIPOS[tipo].titulo.toLowerCase()} (${clase})`} cuentas={libres.filter((c) => c.clase === clase && noEsDinero(c))} />
      {tipo === "cobrar" && (
        <div className="field cfg-confirma frm-todo">
          <label><input type="checkbox" name="rinde" /><span>Sus deudas se rinden: es dinero entregado para gastar, que se devuelve o se justifica. Un préstamo solo se cobra.</span></label>
        </div>
      )}
    </FormAccion>
  );

  return (
    <>
      <div className="caja">
        <h2 className="sec">1. Cuentas donde quedan las deudas</h2>
        <p className="hint">Una cuenta marcada solo recibe movimientos de deudas. Si la cuenta ya tiene líneas en el libro, no se puede marcar ni desmarcar nunca: en ese caso usa una cuenta nueva del plan.</p>
        <AvisoPagina />
        {marcadas.length === 0 ? <p>Todavía no hay cuentas marcadas.</p> : (
          <Tabla etiqueta="Cuentas de deudas" apilada>
            <thead><tr><th scope="col">Cuenta</th><th scope="col">Nombre</th><th scope="col">Uso</th><th scope="col">Moneda</th><th scope="col">Se rinde</th>{edita && <th scope="col">Acción</th>}</tr></thead>
            <tbody>
              {marcadas.map((m) => (
                <tr key={m.cuenta_codigo}>
                  <td className="num">{m.cuenta_codigo}</td><td>{m.nombre ?? "No está en el plan vigente"}</td><td>{TIPOS[m.tipo].titulo}</td><td data-rotulo="Moneda">{m.moneda ?? "—"}</td><td data-rotulo="Se rinde">{m.tipo === "pagar" ? "—" : m.rinde ? "Sí" : "No"}</td>
                  {edita && (
                    <td>
                      <FormAccion accion={desmarcarCuentaDeuda} boton={<>Desmarcar<span className="sr-only"> la cuenta {m.cuenta_codigo}</span></>} aviso secundario>
                        <input type="hidden" name="cuenta" value={m.cuenta_codigo} />
                      </FormAccion>
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </Tabla>
        )}
        {edita && <details className="acc" open={!marcadas.some((m) => m.tipo === "cobrar")}><summary>Marcar una cuenta por cobrar</summary>{formMarcar("cobrar", "activo")}</details>}
        {edita && <details className="acc" open={!marcadas.some((m) => m.tipo === "pagar")}><summary>Marcar una cuenta por pagar</summary>{formMarcar("pagar", "pasivo")}</details>}
      </div>
      <div className="caja">
        <h2 className="sec">2. Cobros y pagos de deudas</h2>
        <p className="hint">Sirve para registrar el dinero que entra (recibo de la serie RC) y el que sale (serie EG). Lo que se gane o se pierda por el cambio del dólar va a estas dos cuentas.</p>
        {inactivo ? (
          <p className="hint cfg-alerta">El concepto {inactivo.codigo} está inactivo: actívalo en <Link href="/configuracion/conceptos" className="enlace">Conceptos</Link>.</p>
        ) : sinSerie.length ? (
          <p className="hint">Antes hay que fijar el número inicial de {sinSerie.length === 1 ? `la serie ${sinSerie[0]}` : `las series ${sinSerie.join(" y ")}`}.{" "}
            {edita ? <Link href="/configuracion/series" className="enlace">Fijarlo en Series de recibos</Link> : "Lo hacen Contabilidad o Administración, en Series de recibos."}</p>
        ) : listo ? (
          <>
            <p>Configurado. Ganancia: <b className="num">{a.ganancia}</b> {nombre(a.ganancia)}. Pérdida: <b className="num">{a.perdida}</b> {nombre(a.perdida)}.</p>
            {edita && <details className="acc"><summary>Cambiar las cuentas</summary>{formConceptos}</details>}
          </>
        ) : formConceptos || <p className="hint">Sin configurar todavía.</p>}
      </div>
      {edita && <p className="hint">Las cuentas nuevas se agregan en el <Link href="/plan" className="enlace">Plan de cuentas</Link>.</p>}
    </>
  );
}
