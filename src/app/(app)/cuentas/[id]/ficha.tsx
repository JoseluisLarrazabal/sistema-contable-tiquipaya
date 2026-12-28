"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { AnularAsiento, type Asiento } from "@/components/anular-asiento";
import { AnularRecibos } from "@/components/anular-recibos";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { TIPOS } from "@/lib/obligaciones-entrada";
import { rutaAsiento, rutaMayorCodigo, rutaRecibo } from "@/lib/libros";
import { escribe, LECTURA, soloMira, type Rol } from "@/lib/menu";
import { tasaTexto } from "@/lib/tesoreria-entrada";
import { anularAsiento, releerFicha } from "../acciones";
import { EtiquetaEstado, monto } from "../comun";
import type { LecturaFicha, Movimiento } from "../datos";
import { useImprimir } from "../use-imprimir";
import { Cobro } from "./cobro";
import { Reclasificar } from "./reclasificar";
import { Rendicion } from "./rendicion";

export function FichaDeuda({ id, usuario, rol, inicial }: { id: string; usuario: string; rol: Rol; inicial: LecturaFicha | null }) {
  const [lectura, setLectura] = useState<LecturaFicha | null>(inicial);
  const [alDia, setAlDia] = useState(inicial !== null); // false = la última lectura falló
  const [recibo, setRecibo] = useState<string | null>(null); // operación que se anula
  const [asiento, setAsiento] = useState<Asiento | null>(null);
  const imp = useImprimir();

  async function refrescar(cambio = false) {
    try {
      const r = await releerFicha(id, cambio);
      if (r.ok) setLectura(r.lectura);
      setAlDia(r.ok);
    } catch (e) {
      unstable_rethrow(e);
      setAlDia(false);
    }
  }
  // Al montar y cuando Next vuelve a mostrar la pantalla oculta: saldo fresco.
  useEffect(() => {
    void refrescar(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const desfasada = !alDia && (
    <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudo leer la deuda: lo que se ve puede estar desfasado. <button type="button" className="enlace" onClick={() => void refrescar()}>Volver a leer</button></span></p>
  );
  if (!lectura) return <><h1 id="titulo" className="h1-soc">Deuda</h1>{desfasada || <p role="status">Cargando…</p>}</>;

  const { ficha, catalogos } = lectura;
  const palabras = TIPOS[ficha.tipo];
  const usd = ficha.moneda === "USD";
  const puede = rol === "CON" && Number(ficha.saldo) > 0 && ficha.estado !== "anulada";
  const conMovimientos = ficha.movimientos.some((m) => m.clase === "aplicacion" && !m.anulado);
  const nombreDe = (m: Movimiento) => (m.clase === "origen" ? "Origen de la deuda" : m.operacion_id ? palabras.movimiento : ficha.tipo === "cobrar" ? "Rendición o traslado" : "Traslado");
  const comprobante = (m: Movimiento) => (m.serie ? `${m.serie} ${String(m.numero).padStart(6, "0")}` : `Asiento N.º ${m.asiento_numero ?? "—"}`);
  const destino = (m: Movimiento) => (!LECTURA.includes(rol) ? null : m.operacion_id ? rutaRecibo(m.operacion_id) : m.asiento_id && rutaAsiento(m.asiento_id));
  const seAnula = (m: Movimiento) => !m.anulado && (m.clase !== "origen" || !conMovimientos);
  const conCuotas = ficha.cuotas.length > 1 || ficha.cuotas.some((c) => c.vencimiento);

  return (
    <>
      <div className="soc-head">
        <h1 id="titulo">{ficha.codigo}</h1>
        <span className="etq">{palabras.titulo}</span>
        <EtiquetaEstado estado={ficha.estado} />
      </div>
      {desfasada}

      <div className="caja">
        <dl className="cta-datos">
          <dt>{ficha.tipo === "cobrar" ? "Nos debe" : "Le debemos a"}</dt><dd><Link href={`/socios/persona/${ficha.persona_id}`}>{ficha.persona}</Link></dd>
          <dt>Saldo</dt><dd><b className="num">{monto(ficha.saldo, ficha.moneda)}</b>{usd && <span className="hint"> · en libros {monto(ficha.saldo_bs, "BOB")}</span>}</dd>
          <dt>Importe de la deuda</dt><dd className="num">{monto(ficha.importe, ficha.moneda)}</dd>
          <dt>{ficha.tipo === "cobrar" ? "Cobrado, rendido o trasladado" : "Pagado o trasladado"}</dt><dd className="num">{monto(ficha.aplicado, ficha.moneda)}</dd>
          <dt>Fecha</dt><dd className="num">{formatearFecha(ficha.fecha)}</dd>
          <dt>Próximo vencimiento</dt><dd className="num">{ficha.vence ? formatearFecha(ficha.vence) : Number(ficha.saldo) > 0 ? "Sin fecha" : "—"}</dd>
          <dt>Cuenta</dt><dd className="num">{ficha.cuenta}{catalogos.deuda.find((c) => c.cuenta_codigo === ficha.cuenta)?.nombre ? ` · ${catalogos.deuda.find((c) => c.cuenta_codigo === ficha.cuenta)!.nombre}` : ""}{LECTURA.includes(rol) && <> · <Link href={rutaMayorCodigo(ficha.cuenta, ficha.persona_id)}>Ver su Mayor</Link></>}</dd>
          {ficha.vehiculo && <><dt>Vehículo</dt><dd>{ficha.vehiculo}</dd></>}
          {ficha.tasa_pactada !== null && <><dt>Tasa de la deuda</dt><dd className="num">{tasaTexto(Number(ficha.tasa_pactada))}</dd></>}
          <dt>Descripción</dt><dd>{ficha.descripcion}</dd>
          {ficha.respaldo && <><dt>Respaldo</dt><dd>{ficha.respaldo}</dd></>}
        </dl>
      </div>

      {conCuotas && (
        <>
          <h2 className="sec" id="cta-cuotas">Cuotas</h2>
          <div className="recent" role="region" aria-labelledby="cta-cuotas" tabIndex={0}>
            <table className="tbl" aria-labelledby="cta-cuotas">
              <thead><tr><th scope="col">N.º</th><th scope="col">Vence</th><th scope="col" className="num">Importe</th><th scope="col" className="num col-rec">Cubierto</th><th scope="col" className="num">Pendiente</th><th scope="col">Estado</th></tr></thead>
              <tbody>
                {ficha.cuotas.map((c) => (
                  <tr key={c.n}>
                    <td className="cta-mono">{c.n}</td>
                    <td className="cta-mono">{c.vencimiento ? formatearFecha(c.vencimiento) : "Sin fecha"}</td>
                    <td className="num">{monto(c.importe, ficha.moneda)}</td>
                    <td className="num col-rec">{monto(c.aplicado, ficha.moneda)}</td>
                    <td className="num">{monto(c.pendiente, ficha.moneda)}</td>
                    <td>{ficha.estado === "anulada" ? <span className="tag-void">Anulada</span> : Number(c.pendiente) <= 0 ? <span className="etq etq-ok">Pagada</span> : c.vencida ? <span className="etq etq-falta">Vencida</span> : <span className="etq">Pendiente</span>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      {/* Quien solo mira no los monta: ni restauran ni consultan un envío guardado de cuando escribía. */}
      {!soloMira(rol) && <>
        <Cobro ficha={ficha} catalogos={catalogos} usuario={usuario} puede={puede} alCambiar={() => void refrescar()} />
        {ficha.tipo === "cobrar" && <Rendicion ficha={ficha} catalogos={catalogos} usuario={usuario} puede={puede} alCambiar={() => void refrescar()} />}
        <Reclasificar ficha={ficha} catalogos={catalogos} usuario={usuario} puede={puede} alCambiar={() => void refrescar()} />
      </>}

      <h2 className="sec" id="cta-mov">Movimientos</h2>
      <p className="err" role="alert">{imp.error}</p>
      <div className="recent" role="region" aria-labelledby="cta-mov" tabIndex={0}>
        <table className="tbl cta-mov" aria-labelledby="cta-mov">
          <thead><tr><th scope="col">Movimiento</th><th scope="col" className="num">Importe</th><th scope="col" className="col-rec">Registrado por</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
          <tbody>
            {ficha.movimientos.map((m) => (
              <tr key={m.id} className={m.anulado ? "void" : undefined}>
                <td className="cta-que">{nombreDe(m)}{m.anulado && <span className="tag-void">Anulado</span>}
                  <span className="hint cta-mono">{formatearFecha(m.fecha)} · {destino(m) ? <Link prefetch={false} href={destino(m)!}>{comprobante(m)}</Link> : comprobante(m)}</span></td>
                <td className="num">{monto(m.importe, ficha.moneda)}</td>
                <td className="cut col-rec" title={m.creado_por ?? undefined}>{m.creado_por ?? "—"}</td>
                <td>
                  {!soloMira(rol) && m.operacion_id && (
                    <button type="button" className="enlace" disabled={imp.imprimiendo} aria-label={`Imprimir ${comprobante(m)}`} onClick={() => void imp.imprimir(m.operacion_id!)}>Imprimir</button>
                  )}
                  {seAnula(m) && escribe(rol) && (
                    <> <button type="button" className="enlace enlace-peligro" aria-label={`Anular ${comprobante(m)}`}
                      onClick={() => (m.operacion_id ? setRecibo(m.operacion_id) : setAsiento({ id: m.asiento_id!, numero: m.asiento_numero, fecha: m.fecha }))}>Anular</button></>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {conMovimientos && escribe(rol) && <p className="hint">El origen de la deuda se puede anular cuando no quede ningún {palabras.movimiento.toLowerCase()}{ficha.tipo === "cobrar" && ", rendición"} o traslado vigente: anula primero esos.</p>}

      <AnularRecibos destino={recibo ? { operacion: recibo } : null} alCerrar={() => setRecibo(null)} alAnular={() => void refrescar(true)} />
      <AnularAsiento anular={anularAsiento} efecto="No se borra nada: se crea la anulación con la fecha de hoy y el saldo de la deuda vuelve a como estaba." asiento={asiento} alCerrar={() => setAsiento(null)} alAnular={() => void refrescar()} />
      {imp.hoja}
    </>
  );
}
