import Link from "next/link";
import { AnularMovimiento } from "@/components/anular-movimiento";
import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { FechaTexto } from "@/components/fecha-texto";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { comprobante } from "@/lib/impresion";
import { LIBROS, rutaRecibo } from "@/lib/libros";
import { escribe, type Rol } from "@/lib/menu";
import { validarPeriodo } from "@/lib/reportes";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina, Tabla } from "../../configuracion/pagina";
import { anotarBoleta, registrar } from "./acciones";
import { Imprimir } from "./imprimir";
import { Selector } from "./selector";

export const metadata = { title: "Movimientos del banco" };

type Cuenta = { codigo: string; nombre: string; uso: string };
type Concepto = { codigo: string; nombre: string; uso: string | null; naturaleza: string; serie: string; fondo: string | null; requisito: string | null; exige_persona: boolean; roles_habilitados: string[] };
type Mov = {
  operacion_id: string; fecha: string; serie: string; numero: number; banco: string; concepto: string; beneficiario: string | null; detalle: string; referencia: string | null;
  sentido: "entrada" | "salida"; total: number; moneda: "BOB" | "USD"; anulado: boolean;
};

type Deposito = { operacion_id: string; fecha: string; serie: string; numero: number; caja: string; banco: string; total: number; moneda: "BOB" | "USD"; boleta: string | null };

// max_rows de PostgREST: una lista más larga llega cortada sin avisar.
const TOPE = 1000;

export default function Page({ searchParams }: PageProps<"/caja/banco">) {
  return <Pagina titulo="Movimientos del banco" hijo={(rol) => Banco(rol, searchParams)} volver={{ href: "/caja", texto: "Cajas y arqueo" }} />;
}

async function Banco(rol: Rol, searchParams: PageProps<"/caja/banco">["searchParams"]) {
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const periodo = validarPeriodo(uno(sp.desde), uno(sp.hasta), hoyIso(), LIBROS.diario.maxDias);
  // Sin fechas no hay filtro: lo último de cada lista.
  const filtro = periodo.ok && periodo.explicito ? periodo : null;
  const supabase = await crearCliente();
  const depositos = () => supabase.from("v_depositos").select("operacion_id, fecha, serie, numero, caja, banco, total, moneda, boleta").lte("fecha", hoyIso())
    .order("fecha", { ascending: false }).order("numero", { ascending: false }); // los de mañana todavía no se depositan
  const movimientos = supabase.from("v_banco_movimientos").select("operacion_id, fecha, serie, numero, banco, concepto, beneficiario, detalle, referencia, sentido, total, moneda, anulado")
    .order("fecha", { ascending: false }).order("created_at", { ascending: false });
  const conNumero = depositos().eq("pendiente", false);
  const [cuentas, conceptos, fondos, movs, sinBoleta, conBoleta] = await Promise.all([
    supabase.from("v_cajas_catalogo").select("codigo, nombre, uso").eq("tipo", "banco").eq("moneda", "BOB").order("uso", { ascending: false }).order("codigo"),
    supabase.from("v_conceptos").select("codigo, nombre, uso, naturaleza, serie, fondo, requisito, exige_persona, roles_habilitados").eq("activo", true).eq("importe_libre", true).order("nombre"),
    supabase.from("v_centros_costo").select("codigo, nombre, vigente_hasta").order("codigo"),
    filtro ? movimientos.gte("fecha", filtro.desde).lte("fecha", filtro.hasta) : movimientos.limit(50),
    depositos().eq("pendiente", true), // todos: uno olvidado no puede quedar fuera de la lista
    filtro ? conNumero.gte("fecha", filtro.desde).lte("fecha", filtro.hasta) : conNumero.limit(20),
  ]);
  const falla = cuentas.error ?? conceptos.error ?? fondos.error ?? movs.error ?? sinBoleta.error ?? conBoleta.error;
  if (falla) {
    console.error(`banco: ${falla.code ?? ""} ${falla.message}`);
    return <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudieron cargar los movimientos del banco. Vuelve a intentarlo.</p>;
  }
  const bancos = cuentas.data as Cuenta[], lista = (movs.data ?? []) as Mov[];
  // Los mismos que admite registrar_movimiento_banco; la base lo vuelve a comprobar.
  const admitidos = (conceptos.data as Concepto[]).filter((c) => c.roles_habilitados.includes("CON"));
  const propios = admitidos.filter((c) => c.uso === "banco_comision" || c.uso === "banco_interes");
  const otros = admitidos.filter((c) => !c.uso && !c.requisito && !c.exige_persona && ["ingreso_libre", "pasivo_tercero"].includes(c.naturaleza) && !["HR", "AH", "EG"].includes(c.serie));
  const falta = [["banco_comision", "la comisión"], ["banco_interes", "el interés"]].filter(([u]) => !propios.some((c) => c.uso === u)).map(([, t]) => t);
  const sinFondo = [...propios, ...otros].filter((c) => !c.fondo).map((c) => c.nombre);
  const enFechas = filtro && (filtro.desde === filtro.hasta ? `del ${formatearFecha(filtro.desde)}` : `del ${formatearFecha(filtro.desde)} al ${formatearFecha(filtro.hasta)}`);
  return (
    <>
      <p className="hint">Lo que el banco cobra o abona por su cuenta: comisiones, intereses y depósitos que no pasaron por una caja. Un pago con cheque o transferencia se registra en <Link href="/egresos">Egresos</Link>; si paga una deuda (sueldo, proveedor), en <Link href="/cuentas">CxC y CxP</Link>; y un depósito desde una caja, en <Link href="/caja/traspasos">Traspasos</Link>.</p>
      {rol === "CON" && (bancos.length === 0 ? <p className="hint-alerta">Falta dar de alta el banco en bolivianos: su cuenta puede estar ya en el plan, pero hacen falta el nombre del banco y el número. Se escriben una vez en <Link href="/configuracion/cajas">Cajas y bancos</Link>.</p> : (
        <>
          {falta.length > 0 && <p className="hint-alerta">Falta el concepto para {falta.join(" y ")}: créalo en <Link href="/configuracion/conceptos">Conceptos</Link> con el uso «Banco».</p>}
          <FormAccion accion={registrar} boton="Registrar movimiento">
            <Selector id="bco-cuenta" name="banco" etiqueta="Cuenta" defaultValue={bancos[0].codigo}>
                {bancos.map((b) => <option key={b.codigo} value={b.codigo}>{b.nombre}{b.uso === "ahorro" ? " (ahorros)" : ""}</option>)}
            </Selector>
            <Selector id="bco-concepto" name="concepto" etiqueta="Movimiento" required defaultValue="">
                <option value="" disabled>Elige</option>
                {propios.length > 0 && <optgroup label="Propios del banco">{propios.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}{c.naturaleza === "egreso" ? " (sale)" : " (entra)"}</option>)}</optgroup>}
                {otros.length > 0 && <optgroup label="Depósitos en el banco general">{otros.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre}</option>)}</optgroup>}
            </Selector>
            <Selector id="bco-fondo" name="fondo" etiqueta="Fondo" defaultValue="" ayuda={sinFondo.length > 0 ? `Elígelo para ${sinFondo.join(", ")}: no tienen fondo propio.` : undefined}>
              <option value="">El del concepto</option>
              {(fondos.data as { codigo: string; nombre: string; vigente_hasta: string | null }[]).filter((x) => !x.vigente_hasta || x.vigente_hasta >= hoyIso()).map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
            </Selector>
            <Campo id="bco-importe" name="importe" etiqueta="Importe (Bs)" inputMode="decimal" autoComplete="off" required maxLength={16} />
            <Campo id="bco-fecha" name="fecha" type="date" etiqueta="Fecha del extracto" required defaultValue={hoyIso()} max={hoyIso()} ayuda="Puede ser de un día ya cerrado, si el mes sigue abierto." />
            <Campo id="bco-ref" name="referencia" etiqueta="Referencia" required maxLength={200} autoComplete="off" spellCheck={false} ayuda="Número de la operación o de la nota del banco." />
            <Campo id="bco-dep" name="depositante" etiqueta="Quién depositó" maxLength={200} autoComplete="off" ayuda="Solo en un depósito de otra persona o empresa." />
            <Campo id="bco-det" name="detalle" etiqueta="Detalle" maxLength={500} autoComplete="off" ayuda="Opcional. Sale en la glosa del asiento." />
          </FormAccion>
        </>
      ))}
      <h2 className="sec">Ver de fecha a fecha</h2>
      <form method="get" className="fecha-form" key={`${filtro?.desde}|${filtro?.hasta}`}>
        <span className="fecha-form">
          <label htmlFor="desde">Desde</label>
          <FechaTexto id="desde" name="desde" className="input" defaultValue={filtro?.desde ?? ""} max={hoyIso()} required />
        </span>
        <span className="fecha-form">
          <label htmlFor="hasta">Hasta</label>
          <FechaTexto id="hasta" name="hasta" className="input" defaultValue={filtro?.hasta ?? ""} max={hoyIso()} required />
        </span>
        <button type="submit" className="btn">Ver</button>
        {filtro && <Link href="/caja/banco" className="btn">Quitar fechas</Link>}
      </form>
      {!periodo.ok && <p className="err" role="alert"><Icono nombre="circle-alert" />{periodo.mensaje} Se muestra lo último.</p>}
      {(lista.length >= TOPE || (conBoleta.data?.length ?? 0) >= TOPE) && <p className="hint-alerta" role="status">La lista está incompleta: solo salen {TOPE} renglones. Acorta las fechas para verlos todos.</p>}
      <Depositos lista={[...sinBoleta.data!, ...conBoleta.data!] as Deposito[]} actua={escribe(rol)} enFechas={enFechas} />
      <h2 className="sec">{enFechas ? `Movimientos ${enFechas}` : "Últimos movimientos"}</h2>
      {lista.length === 0 ? <p>{enFechas ? "No hay movimientos propios del banco en esas fechas." : "Todavía no hay movimientos propios del banco."}</p> : (
        <Tabla etiqueta={enFechas ? `Movimientos del banco ${enFechas}` : "Últimos movimientos del banco"}>
          <thead><tr><th scope="col">Fecha</th><th scope="col">Comprobante</th><th scope="col">Cuenta</th><th scope="col">Movimiento</th><th scope="col">Referencia</th><th scope="col" className="num imp">Entra</th><th scope="col" className="num imp">Sale</th>{escribe(rol) && <th scope="col"><span className="sr">Acciones</span></th>}</tr></thead>
          <tbody>
            {lista.map((m) => {
              const recibo = comprobante(m);
              const monto = `${m.moneda === "USD" ? "USD " : ""}${formatearMonto(aCentavos(Number(m.total)))}`;
              return (
                <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                  <td className="mono">{formatearFecha(m.fecha)}</td>
                  <td className="mono"><Link prefetch={false} href={rutaRecibo(m.operacion_id)} title="Ver su asiento">{recibo}</Link>{m.anulado &&  <span className="tag-void">Anulado</span>}</td>
                  <td>{m.banco}</td>
                  <td>{m.concepto}<span className="cor-dato">{[m.beneficiario, m.detalle !== m.concepto && m.detalle].filter(Boolean).join(" · ")}</span></td>
                  <td>{m.referencia}</td>
                  <td className="num imp entra">{m.sentido === "entrada" && monto}</td>
                  <td className="num imp sale">{m.sentido === "salida" && monto}</td>
                  {escribe(rol) && <td>{Number(m.total) >= 0.1 && <Imprimir operacion={m.operacion_id} comprobante={recibo} />}{!m.anulado && <> <AnularMovimiento operacion={m.operacion_id} recibo={recibo} /></>}</td>}
                </tr>
              );
            })}
          </tbody>
        </Tabla>
      )}
    </>
  );
}

// Los pases que hace el cierre del día. El número de la boleta se conoce después, al volver del banco.
function Depositos({ lista, actua, enFechas }: { lista: Deposito[]; actua: boolean; enFechas: string | null }) {
  return (
    <>
      <h2 className="sec">Depósitos del cierre del día</h2>
      {actua && <AvisoPagina />}
      {lista.length === 0 ? <p>{enFechas ? "No hay depósitos del cierre sin boleta ni en esas fechas." : "Todavía no hay depósitos del cierre."}</p> : (
        <>
          <p className="hint">{actua ? "Anota el número de la boleta que da el banco. " : ""}Primero salen todos los que no la tienen y después {enFechas ? `los que sí, ${enFechas}` : "los 20 últimos que sí"}.</p>
          <ul className="cie-pases">
            {lista.map((d) => {
              const recibo = comprobante(d);
              return (
                <li key={d.operacion_id}>
                  <b className="num">{recibo}</b> · {formatearFecha(d.fecha)} · {d.moneda === "USD" ? "USD" : "Bs"} {formatearMonto(aCentavos(Number(d.total)))} de {d.caja} a {d.banco}. {d.boleta ? <>Boleta <b className="num">{d.boleta}</b></> : <b>Sin boleta</b>}
                  {actua && (
                    <details className="acc">
                      <summary>{d.boleta ? "Corregir la boleta" : "Anotar la boleta"}<span className="sr"> del depósito {recibo}</span></summary>
                      <FormAccion accion={anotarBoleta} boton="Guardar boleta" secundario aviso>
                        <input type="hidden" name="operacion" value={d.operacion_id} />
                        <Campo id={`bol-${d.operacion_id}`} name="boleta" etiqueta="Número de boleta" defaultValue={d.boleta ?? ""} maxLength={60} spellCheck={false} required />
                      </FormAccion>
                    </details>
                  )}
                </li>
              );
            })}
          </ul>
        </>
      )}
    </>
  );
}
