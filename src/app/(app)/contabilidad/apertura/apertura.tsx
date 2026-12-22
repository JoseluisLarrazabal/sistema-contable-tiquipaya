"use client";

import { useEffect, useState, useTransition } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { AnularAsiento, type Asiento } from "@/components/anular-asiento";
import { Icono } from "@/components/icono";
import { MAX_BYTES, MAX_FILAS } from "@/lib/apertura-csv";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearBs, formatearMonto } from "@/lib/dinero";
import { escribe, soloMira, type Rol } from "@/lib/menu";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import {
  anularApertura, consultarApertura, registrarApertura, releerEstado, revisarApertura,
  type Carga, type DocApertura, type EntradaApertura, type EstadoApertura, type Revision,
} from "./acciones";

const VACIA: EntradaApertura = { fecha: "", puente: "", archivo: "", csv: "", revision: "" };
const TIPOS: Record<string, string> = { cuenta: "Cuentas contables", caja: "Caja y bancos", ahorro: "Ahorro de socios" };
const monto = (n: number) => (n ? formatearMonto(aCentavos(n)) : "");
const bs = (n: number) => formatearBs(aCentavos(Math.abs(n)));
// queda = saldo acreedor de la puente: positivo, sobran saldos del debe (faltan del haber).
const lado = (queda: number) => (queda > 0 ? "del haber (deudas por pagar, ahorros, patrimonio)" : "del debe (caja, bancos, deudas por cobrar, bienes)");
const llaveDe = (e: EntradaApertura) => JSON.stringify([e.fecha, e.puente, e.csv]);

export function Apertura({ usuario, rol, inicial }: { usuario: string; rol: Rol; inicial: EstadoApertura | null }) {
  const [estado, setEstado] = useState(inicial);
  const [alDia, setAlDia] = useState(inicial !== null); // false = la última lectura falló
  const [anular, setAnular] = useState<Asiento | null>(null);
  const [revision, setRevision] = useState<{ llave: string; r: Revision } | null>(null);
  const [falloRevision, setFalloRevision] = useState("");
  const [confirmada, setConfirmada] = useState<Revision | null>(null); // la revisión confirmada: cada revisión nueva llega sin confirmar
  const [revisando, empezar] = useTransition();

  async function releer() {
    try {
      const r = await releerEstado();
      if (r.ok) setEstado(r.estado);
      setAlDia(r.ok);
    } catch (e) {
      unstable_rethrow(e);
      setAlDia(false);
    }
  }

  const envio = useEnvio<EntradaApertura, DocApertura>({
    llave: "apertura", usuario, vacia: VACIA, que: "la carga",
    validar: (f, reintento) => (reintento || (revision?.llave === llaveDe(f) && !revision.r.errores.length)
      ? { ok: true } : { ok: false, campo: "archivo", error: "Revisa el archivo antes de registrar." }),
    registrar: registrarApertura,
    consultar: consultarApertura,
    alRegistrar: () => { setRevision(null); void releer(); },
    alRechazar: () => { setRevision(null); void releer(); },
    trasDescartar: "archivo",
  });
  const { f, id, editable, doc } = envio;
  // La fecha es la de hoy mientras no se elija otra; la puente, la que fijó la primera carga.
  const entrada: EntradaApertura = { ...f, fecha: f.fecha || estado?.hoy || "", puente: estado?.puente ?? f.puente };
  const llave = llaveDe(entrada);
  const r = revision?.llave === llave ? revision.r : null;
  const limpia = !!r && !r.errores.length;

  useEffect(() => {
    void releer(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
  }, []);

  function revisar() {
    setFalloRevision("");
    setConfirmada(null);
    envio.poner({}); // borra el rechazo del intento anterior
    empezar(async () => {
      try {
        const x = await revisarApertura(entrada);
        if (x.ok) setRevision({ llave, r: x.revision });
        else setFalloRevision(x.error);
      } catch (e) {
        unstable_rethrow(e);
        setFalloRevision("No hay conexión con el servidor. El archivo sigue elegido; vuelve a revisarlo.");
      }
    });
  }

  async function elegir(archivo: File | undefined) {
    setFalloRevision("");
    if (!archivo) return;
    if (archivo.size > MAX_BYTES) { envio.poner({ archivo: "", csv: "" }); return setFalloRevision(`El archivo pesa ${Math.ceil(archivo.size / 1024)} KB y el máximo es ${MAX_BYTES / 1024} KB.`); }
    try {
      envio.poner({ archivo: archivo.name, csv: await archivo.text() });
    } catch {
      setFalloRevision("No se pudo leer el archivo. Vuelve a elegirlo.");
    }
  }

  if (!estado) {
    return <p className="err" role="alert"><Icono nombre="circle-alert" /><span>No se pudieron leer los saldos de apertura. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>;
  }

  return (
    <>
      {!alDia && <p className="err" role="alert"><Icono nombre="circle-alert" /><span>Lo que ves puede estar desactualizado. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>}

      {estado.puente && estado.queda !== null && (
        estado.queda === 0
          ? <p className="hint">La cuenta puente {estado.puente} está en cero: lo cargado cuadra.</p>
          : (
            <div>
              <p className="total"><span className="tl">Queda por cuadrar</span> <span className="tv num">{bs(estado.queda)}</span></p>
              <p className="hint">Es el saldo de la cuenta puente {estado.puente}. Faltan saldos {lado(estado.queda)} por ese importe: la apertura es provisional hasta cargarlos.</p>
            </div>
          )
      )}

      {!estado.plan ? (
        <p className="cfg-alerta">No hay un plan de cuentas activo: sin él no se pueden cargar saldos. <Link href="/configuracion/plan">{soloMira(rol) ? "Ver el plan de cuentas" : "Activar el plan de cuentas"}</Link></p>
      ) : soloMira(rol) ? null : estado.puente && !estado.puentes.length ? (
        <p className="cfg-alerta">La cuenta puente {estado.puente}, fijada por la primera carga, ya no sirve en el plan vigente: no se pueden cargar más saldos. Lo que falte se registra con asientos manuales.</p>
      ) : doc ? (
        <div className="frm">
          <div className="ok-band" role="status"><Icono nombre="check" /><h2>{doc.anulado ? "Esa carga ya está anulada" : `Saldos registrados: ${doc.filas} filas`}</h2></div>
          <p><button type="button" className="btn" onClick={envio.nuevo}>Cargar otro archivo</button></p>
        </div>
      ) : (
        <form className="frm" aria-busy={revisando} aria-labelledby="ape-carga-t" onSubmit={(e) => { e.preventDefault(); void envio.enviar(envio.fase === "pendiente" ? undefined : { fecha: entrada.fecha, puente: entrada.puente, revision: r?.revision ?? "" }); }}>
          <h2 id="ape-carga-t" className="sec">Cargar saldos</h2>
          <p><a className="btn" href="/contabilidad/apertura/plantilla" download><Icono nombre="download" />Descargar plantilla</a></p>
          <details className="acc">
            <summary>Cómo llenar el archivo</summary>
            <ul className="cfg-detalle">
              <li><b>cuenta</b>: el número de cuenta en «codigo», el importe en «debe» o en «haber», y el código de la persona solo si la cuenta lo pide.</li>
              <li><b>caja</b>: el código de la caja o del banco en «codigo» y el importe en «debe».</li>
              <li><b>ahorro</b>: el código del socio en «persona» y lo ahorrado en «haber». Ese dinero entra a la caja de ahorro. Si ya está en el banco, registra después su depósito y no lo pongas también en la fila del banco.</li>
              <li><b>deuda</b>: la cuenta de deudas en «codigo», la persona, y «debe» si es por cobrar o «haber» si es por pagar. «vencimiento» y «detalle» son opcionales.</li>
              <li>En dólares llena «dolares»: los bolivianos salen de la tasa registrada de la fecha.</li>
              <li>Los importes van como 1234,50 o 1.234,50. Si usas punto decimal en alguno, no pongas separador de miles con punto. Guarda desde Excel como CSV UTF-8.</li>
            </ul>
          </details>
          <div className="frm-campos">
            <div className="field">
              <label htmlFor={id("fecha")}>Fecha de los saldos</label>
              <input id={id("fecha")} type="date" className="input" required max={estado.hoy} value={entrada.fecha} disabled={!editable}
                aria-invalid={envio.invalido("fecha")} aria-describedby={envio.desc("fecha")} onChange={(e) => envio.poner({ fecha: e.target.value })} />
            </div>
            <div className="field">
              <label htmlFor={id("puente")}>Cuenta puente</label>
              <select id={id("puente")} className="input" required value={entrada.puente} disabled={!editable || !!estado.puente}
                aria-invalid={envio.invalido("puente")} aria-describedby={envio.desc("puente", id("puente-a"))} onChange={(e) => envio.poner({ puente: e.target.value })}>
                <option value="" disabled>{estado.puentes.length ? "Elige…" : "El plan no tiene cuentas de patrimonio"}</option>
                {estado.puentes.map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nombre}</option>)}
              </select>
              <span id={id("puente-a")} className="hint">{estado.puente ? "La fijó la primera carga." : "Cuenta de patrimonio contra la que entra cada saldo. La primera carga la fija."}</span>
            </div>
            <div className="field">
              <label htmlFor={id("archivo")}>Archivo CSV</label>
              <input id={id("archivo")} type="file" accept=".csv,text/csv" className="input" disabled={!editable}
                aria-invalid={envio.invalido("archivo")} aria-describedby={envio.desc("archivo", id("archivo-a"))}
                onClick={(e) => { e.currentTarget.value = ""; }} // el mismo archivo corregido vuelve a leerse
                onChange={(e) => void elegir(e.target.files?.[0])} />
              <span id={id("archivo-a")} className="hint">{f.archivo ? `Leído: ${f.archivo}. Si lo corriges, vuelve a elegirlo.` : `Hasta ${MAX_FILAS} filas por carga.`}</span>
            </div>
          </div>
          <div className="frm-pie">
            <button type="button" className="btn" disabled={!editable || revisando || !f.csv} onClick={revisar}>
              {revisando ? <><Icono nombre="loader-circle" className="spin" />Revisando…</> : "Revisar archivo"}
            </button>
            <p role="alert" className="err">{falloRevision && <><Icono nombre="circle-alert" /><span>{falloRevision}</span></>}</p>
          </div>

          <div aria-live="polite" className="frm">
            {r && r.errores.length > 0 && (
              <>
                <p className="cfg-alerta">{r.errores.length === 1 ? "Hay 1 error" : `Hay ${r.errores.length} errores`}: corrige el archivo y vuelve a elegirlo. No se registró nada.</p>
                <ul className="cfg-detalle" tabIndex={0} aria-label="Errores del archivo">{r.errores.map((e, i) => <li key={i}>{e}</li>)}</ul>
              </>
            )}
            {limpia && (
              <>
                <div className="recent" role="region" aria-label="Totales del archivo" tabIndex={0}>
                  <table className="rep-tbl">
                    <thead><tr><th scope="col">Qué se carga</th><th scope="col" className="num">Filas</th><th scope="col" className="num">Debe Bs</th><th scope="col" className="num">Haber Bs</th></tr></thead>
                    <tbody>
                      {r.por_tipo.map((t) => (
                        <tr key={t.tipo + t.lado}>
                          <td>{t.tipo === "deuda" ? `Deudas por ${t.lado === "debe" ? "cobrar" : "pagar"}` : TIPOS[t.tipo]}{t.usd ? <span className="hint"> (incluye USD {monto(t.usd)})</span> : null}</td>
                          <td className="num">{t.filas}</td>
                          <td className="num">{t.lado === "debe" || t.tipo === "ahorro" ? monto(t.bs) : ""}</td>
                          <td className="num">{t.lado === "haber" ? monto(t.bs) : ""}</td>
                        </tr>
                      ))}
                    </tbody>
                    <tfoot><tr><th scope="row">Total</th><td className="num">{r.filas}</td><td className="num">{monto(r.debe)}</td><td className="num">{monto(r.haber)}</td></tr></tfoot>
                  </table>
                </div>
                {r.queda === 0 && <p className="okmsg"><Icono nombre="check" /> Sin errores. Al registrarlo la cuenta puente queda en cero.</p>}
                <ListaAvisos a={r.avisos} />
                <div className="field cfg-confirma">
                  <label>
                    <input type="checkbox" checked={confirmada === r} disabled={!editable} onChange={(e) => setConfirmada(e.target.checked ? r : null)} />
                    <span>
                      {r.queda === 0 ? "Confirmo estos saldos." : `Autorizo la apertura provisional: quedan ${bs(r.queda)} por cuadrar (faltan saldos ${lado(r.queda)}).`}
                      {" "}El registro es definitivo: no se edita ni se borra, solo se anula la carga completa.
                    </span>
                  </label>
                </div>
              </>
            )}
          </div>
          <PieEnvio envio={envio} boton="Registrar saldos" bloqueado={revisando || !limpia || confirmada !== r} />
        </form>
      )}

      <section aria-labelledby="ape-lista-t">
        <h2 id="ape-lista-t" className="sec">Cargas anteriores</h2>
        {!estado.cargas.length ? <p className="hint">Todavía no se cargó ningún saldo.</p> : (
          <div className="recent" role="region" aria-label="Cargas anteriores" tabIndex={0}>
            <table className="rep-tbl">
              <thead><tr><th scope="col">Saldos al</th><th scope="col" className="num">Filas</th><th scope="col" className="num">Debe Bs</th><th scope="col" className="num">Haber Bs</th><th scope="col">Registró</th><th scope="col">Estado</th></tr></thead>
              <tbody>{estado.cargas.map((c) => <FilaCarga key={c.id} c={c} puedeAnular={escribe(rol)} alAnular={() => setAnular({ id: c.id, numero: null, fecha: c.fecha })} />)}</tbody>
            </table>
          </div>
        )}
      </section>
      <AnularAsiento asiento={anular} alCerrar={() => setAnular(null)} alAnular={() => { if (doc) envio.nuevo(); setRevision(null); void releer(); }} anular={anularApertura}
        efecto="Se anula la carga entera: no se borra nada, se crean las anulaciones con la fecha de hoy. Si algo de la carga ya se usó (una deuda con pagos o dinero que salió de la caja), no se anula."
        textos={{
          titulo: `Anular la carga de saldos del ${anular ? formatearFecha(anular.fecha) : ""}`,
          hecho: "Carga de saldos anulada",
          nota: "La carga y su anulación quedan guardadas. Puedes corregir el archivo y volver a cargarlo.",
          boton: "Anular la carga",
        }} />
    </>
  );
}

// Lo que conviene mirar antes de confirmar. Lo que queda por cuadrar va en la casilla.
function ListaAvisos({ a }: { a: Revision["avisos"] }) {
  if (!a.cajas.length && !a.cuentas.length && !a.arqueos.length) return null;
  const en = (moneda: "BOB" | "USD", n: number) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(n))}`;
  return (
    <div>
      <p className="cfg-alerta">Revisa antes de confirmar</p>
      <ul className="cfg-detalle">
        {a.cajas.map((c) => <li key={c.codigo}>{c.codigo} · {c.nombre} ya tiene movimientos: hoy hay {en(c.moneda, c.saldo)} y quedará en {en(c.moneda, c.resultante)}. Comprueba que ese importe no esté ya registrado.</li>)}
        {a.cuentas.map((c) => <li key={c.codigo}>La cuenta {c.codigo} · {c.nombre} lleva persona y no está marcada como cuenta de deudas. Con saldo cargado ya no se podrá marcar: si es una deuda, márcala antes en <Link href="/configuracion/deudas">Cuentas de deudas</Link> y usa filas «deuda».</li>)}
        {a.arqueos.map((c) => <li key={"arqueo" + c.codigo}>El último arqueo de {c.codigo} se cerró con una diferencia de {en(c.moneda, c.diferencia)} sin ajustar. Si esa diferencia es este saldo, no la ajustes después: quedaría contada dos veces.</li>)}
      </ul>
    </div>
  );
}

function FilaCarga({ c, puedeAnular, alAnular }: { c: Carga; puedeAnular: boolean; alAnular: () => void }) {
  return (
    <tr className={c.anulada ? "void" : undefined}>
      <td className="mono">{formatearFecha(c.fecha)}</td>
      <td className="num">{c.filas}</td>
      <td className="num">{monto(c.debe)}</td>
      <td className="num">{monto(c.haber)}</td>
      <td>{c.usuario ?? "—"}</td>
      <td className="ape-estado">
        {c.anulada
          ? <><span className="tag-void">Anulada</span> el {formatearFecha(c.anulada.fecha)}: {c.anulada.motivo}</>
          : !puedeAnular ? "Vigente" : <button type="button" className="enlace enlace-peligro" aria-label={`Anular la carga del ${formatearFecha(c.fecha)} de ${c.filas} filas`} onClick={alAnular}>Anular</button>}
      </td>
    </tr>
  );
}
