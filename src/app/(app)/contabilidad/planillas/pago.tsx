"use client";

// Pagar sueldos sin salir de Planillas. No es otro camino de pago: la acción, la validación, la clave y el «sin respuesta» son los de Cuentas.
import { useEffect, useRef, useState, type ReactNode } from "react";
import { flushSync } from "react-dom";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { almacenDeSesion } from "@/lib/envio-pendiente";
import { aCentavos, formatearBs } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { PAGO_VACIO, textoMonto, validarPago, type EntradaPago } from "@/lib/obligaciones-entrada";
import { CABE, EN_CUENTAS, entradaDePago, llavePago, pagarATodos, porGrupos, seguirSaldo, soloDeCuentas, type ResultadoPago } from "@/lib/planilla-pago";
import type { ResultadoLinea } from "@/lib/planilla";
import { consultarPago, registrarPago, type Doc } from "../../cuentas/acciones";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { useImprimir } from "../../cuentas/use-imprimir";
import { ImprimirBoletas } from "./[id]/boletas";
import type { CajaPago } from "./datos";

const numero = (d: Doc) => `${d.serie} ${String(d.numero).padStart(6, "0")}`;
const conSaldo = (c: CajaPago) => `${c.nombre} · hay ${formatearBs(aCentavos(c.saldo))}`;
const contexto = (saldo: number, caja: CajaPago | undefined) => ({ tipo: "pagar" as const, moneda: "BOB" as const, saldo, monedaCaja: caja ? ("BOB" as const) : null, hoy: hoyIso(), banco: !!caja?.banco });

function SaleDe({ id, cajas, valor, alCambiar, ...resto }: { id: string; cajas: CajaPago[]; valor: string; alCambiar: (v: string) => void; disabled?: boolean; "aria-invalid"?: boolean; "aria-describedby"?: string }) {
  return (
    <div className="field">
      <label htmlFor={id}>Sale de</label>
      <select id={id} className="input" value={valor} onChange={(e) => alCambiar(e.target.value)} {...resto}>
        <option value="">Elige la caja o el banco</option>
        {cajas.map((c) => <option key={c.codigo} value={c.codigo}>{conSaldo(c)}</option>)}
      </select>
    </div>
  );
}

// Una persona: su saldo, de dónde sale y cuánto. Después de registrar, el recibo y la boleta.
export function PagarPersona({ obligacion, nombre, saldo, cajas, usuario, bloqueado, boleta }: {
  obligacion: string; nombre: string; saldo: number; cajas: CajaPago[]; usuario: string; bloqueado?: boolean; boleta?: ReactNode;
}) {
  const debe = aCentavos(saldo);
  const [abierta, setAbierta] = useState(false);
  const imp = useImprimir();
  const router = useRouter();
  const limpia = { ...PAGO_VACIO, obligacion, importe: textoMonto(debe) };
  const envio = useEnvio({
    llave: llavePago(obligacion), usuario, vacia: limpia, que: "el pago", trasDescartar: "importe",
    validar: (e: EntradaPago, reintento) => soloDeCuentas(e) ? { ok: false, campo: "falla", error: EN_CUENTAS }
      : validarPago(e, reintento ? undefined : contexto(debe, cajas.find((c) => c.codigo === e.caja))),
    registrar: registrarPago,
    consultar: consultarPago,
    alRechazar: () => router.refresh(), // el rechazo no relee nada solo: sin esto queda el saldo viejo y todo reintento falla
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  const ajeno = soloDeCuentas(f); // un envío guardado desde Cuentas con datos que este formulario no muestra
  // Si el saldo cambia (otro pago), el importe propuesto lo sigue. Sin poner(): no borra la clave ni el error que explica el cambio.
  const [visto, setVisto] = useState(debe);
  if (debe !== visto) {
    setVisto(debe);
    if (fase === "edicion" && !ajeno) envio.setF((a) => { const importe = seguirSaldo(a.importe, visto, debe); return importe === a.importe ? a : { ...a, importe }; });
  }
  if (debe <= 0 && fase === "edicion" && !envio.falla) return null;

  const caja = cajas.find((c) => c.codigo === f.caja);
  const v = validarPago(f);
  const importe = v.ok ? v.importe : null;
  const falta = fase === "edicion" && caja && importe !== null && importe > aCentavos(caja.saldo);
  return (
    <details className="acc cta-acc" open={abierta || fase !== "edicion" || !!envio.falla} onToggle={(e) => setAbierta(e.currentTarget.open)}>
      <summary>{nombre}: {debe > 0 ? `por pagar ${formatearBs(debe)}` : "pagado"}</summary>
      <div className="cta-cuerpo">
        {fase === "hecho" && doc ? (
          <div role="status" className="cta-hecho">
            <p className={doc.anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={doc.anulado ? "triangle-alert" : "check"} /><span>{doc.anulado
              ? `El pago ${numero(doc)} está anulado: la deuda no bajó.` : `Pago registrado: ${numero(doc)}. La deuda baja ${formatearBs(aCentavos(doc.importe))}.`}</span></p>
            {!doc.anulado && (
              <div className="rep-acciones">
                {doc.operacion_id && <button type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(doc.operacion_id!)}>{imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : <><Icono nombre="receipt-text" />Imprimir recibo</>}</button>}
                {boleta}
              </div>
            )}
            <p className="err" role="alert">{imp.error}</p>
            <button type="button" className="btn btn-primary" autoFocus onClick={() => { envio.nuevo(); imp.limpiar(); }}>Listo</button>
            {imp.hoja}
          </div>
        ) : ajeno ? (
          <div className="cta-hecho">
            <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>{EN_CUENTAS} <Link href={`/cuentas/${obligacion}`}>Abrir en Cuentas</Link></span></p>
            {fase !== "edicion" && envio.consulta !== "no_registrado" && <p className="hint" role="status">{envio.consulta === "sin_respuesta" ? "No se pudo comprobar si quedó guardado." : envio.consulta === "entrar" ? "Tu sesión terminó: entra de nuevo." : "Comprobando si quedó guardado…"}</p>}
            {envio.consulta === "sin_respuesta" && <button type="button" className="btn" onClick={() => void envio.consultar()}>Volver a revisar</button>}
            {/* Solo si se sabe que no se guardó. Se vacía entero: nada de lo de Cuentas queda dentro. */}
            {(fase === "edicion" || envio.consulta === "no_registrado") && <button type="button" className="btn" onClick={() => { envio.descartar(); poner(limpia); }}>Descartar ese intento y pagar desde aquí</button>}
          </div>
        ) : (
          <form className="frm" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(); }}>
            {debe > 0 && debe < CABE && <p className="hint">El saldo es menor a 0,10 y no cabe en un recibo.</p>}
            <div className="frm-campos">
              <SaleDe id={id("caja")} cajas={cajas} valor={f.caja} disabled={!editable} aria-invalid={invalido("caja")} aria-describedby={desc("caja")} alCambiar={(c) => poner({ caja: c, respaldo: "" })} />
              {(f.respaldo || caja?.banco) && (
                <div className="field">
                  <label htmlFor={id("respaldo")}>Cheque o transferencia</label>
                  <input id={id("respaldo")} className="input" maxLength={200} autoComplete="off" spellCheck={false} value={f.respaldo} readOnly={!editable} aria-invalid={invalido("respaldo")}
                    aria-describedby={desc("respaldo", id("respaldo-h"))} onChange={(e) => poner({ respaldo: e.target.value })} />
                  <span id={id("respaldo-h")} className="hint">Número del cheque o de la transferencia.</span>
                </div>
              )}
              <div className="field">
                <label htmlFor={id("importe")}>Importe (Bs)</label>
                <input id={id("importe")} className="input num" inputMode="decimal" autoComplete="off" spellCheck={false} value={f.importe} readOnly={!editable} aria-invalid={invalido("importe")}
                  aria-describedby={desc("importe", id("importe-h"))} onChange={(e) => poner({ importe: e.target.value })} />
                <span id={id("importe-h")} className="hint" role="status">{falta ? <b className="dif-mal">No alcanza: en {caja.nombre} hay {formatearBs(aCentavos(caja.saldo))}.</b> : "La fecha es la de hoy. Puede ser una parte."}</span>
              </div>
            </div>
            <PieEnvio envio={envio} bloqueado={bloqueado || debe < CABE} boton={importe !== null && importe > 0 ? `Pagar ${formatearBs(importe)}` : "Pagar"} />
            <p className="hint">Para retener una parte o dar otra fecha al saldo, <Link href={`/cuentas/${obligacion}`}>ábrelo en Cuentas</Link>.</p>
          </form>
        )}
      </div>
    </details>
  );
}

export type LineaPago = { obligacion: string; trabajador: string; nombre: string; saldo: number; r: ResultadoLinea };
type Cabecera = Omit<Parameters<typeof ImprimirBoletas>[0], "boletas" | "texto" | "de">;
type Hecho = ResultadoPago<Doc> & { estado: "pagado" };

// «Pagar a todos» y el pago de cada persona de una planilla aprobada.
export function PagosPlanilla({ lineas, cajas, usuario, cabecera }: { lineas: LineaPago[]; cajas: CajaPago[]; usuario: string; cabecera: Cabecera }) {
  const router = useRouter();
  const [codigo, setCodigo] = useState("");
  const [comun, setComun] = useState("");
  const [propios, setPropios] = useState<Record<string, string>>({});
  const [paso, setPaso] = useState<"elegir" | "confirmar" | "pagando">("elegir");
  const [avance, setAvance] = useState("");
  const [mal, setMal] = useState({ error: "", campo: "" }); // campo: id del que hay que corregir
  const [resultados, setResultados] = useState<ResultadoPago<Doc>[] | null>(null);
  const [tanda, setTanda] = useState(0); // vuelve a montar las fichas después de cada lote
  const enVuelo = useRef(false);
  const panel = useRef<HTMLDivElement>(null);
  const imp = useImprimir();
  useEffect(() => { if (paso === "confirmar" || resultados) panel.current?.focus(); }, [paso, resultados]);

  const caja = cajas.find((c) => c.codigo === codigo);
  const deben = lineas.map((l) => ({ ...l, saldo: aCentavos(l.saldo) })).filter((l) => l.saldo > 0);
  const van = deben.filter((l) => l.saldo >= CABE), fuera = deben.filter((l) => l.saldo < CABE);
  const total = van.reduce((s, l) => s + l.saldo, 0);
  const falta = caja ? total - aCentavos(caja.saldo) : 0;
  const personas = (n: number) => `${n} ${n === 1 ? "persona" : "personas"}`;
  const entradas = () => van.map((l) => ({ obligacion: l.obligacion, nombre: l.nombre, saldo: l.saldo, entrada: entradaDePago(l, codigo, caja?.banco ? propios[l.obligacion]?.trim() || comun : "") }));

  // Antes de confirmar y antes de enviar: lo mismo que valida el pago de una persona. El foco va al campo que falta.
  function revisar() {
    let nuevo = caja ? { error: "", campo: "" } : { error: "Elige la caja o el banco.", campo: "todos-caja" };
    for (const p of caja ? entradas() : []) {
      const v = validarPago(p.entrada, contexto(p.saldo, caja));
      if (v.ok) continue;
      nuevo = { error: `${p.nombre}: ${v.error}`, campo: v.campo !== "respaldo" ? "todos-caja" : propios[p.obligacion] ? `num-${p.obligacion}` : "todos-respaldo" };
      break;
    }
    setMal(nuevo);
    document.getElementById(nuevo.campo)?.focus();
    return !nuevo.error;
  }
  const marca = (id: string) => ({ "aria-invalid": mal.campo === id || undefined, "aria-describedby": mal.campo === id ? "todos-error" : undefined });
  const corregido = () => setMal({ error: "", campo: "" });

  // El botón que se pulsó desaparece: el foco vuelve a la caja (si queda algo por pagar) en vez de perderse.
  function volver(cambio: () => void) {
    flushSync(cambio);
    (document.getElementById("todos-caja") ?? document.getElementById("pagar-titulo"))?.focus();
  }

  async function pagar() {
    if (enVuelo.current) return;
    if (!revisar()) return;
    enVuelo.current = true;
    setPaso("pagando");
    imp.limpiar();
    const pagos = entradas(); // foto de lo confirmado: cada pago que entra cambia la lista en pantalla
    try {
      const r = await pagarATodos<Doc>({
        pagos, usuario, almacen: almacenDeSesion(), nuevaClave: () => crypto.randomUUID(), alAvanzar: (n) => setAvance(`${n + 1} de ${pagos.length}`),
        registrar: registrarPago, consultar: consultarPago,
      });
      setResultados(r);
      // Lo rechazado no revalida: se relee. Sin sesión no: la recarga manda a /entrar y se pierde este resumen.
      if (r.some((x) => x.estado !== "pagado") && !r.some((x) => x.estado !== "pagado" && x.sesion)) router.refresh();
    } finally {
      setTanda((t) => t + 1); // las fichas vuelven a leer lo guardado: lo que el lote resolvió ya no queda en duda
      enVuelo.current = false;
      setPaso("elegir");
    }
  }

  const pagados = (resultados ?? []).filter((x): x is Hecho => x.estado === "pagado");
  const resto = (resultados ?? []).filter((x) => x.estado !== "pagado");
  // Un envío anterior por una parte: cuenta lo que se debe hoy (el saldo de la foto del lote puede ser ya el de después).
  const queda = (x: Hecho) => (x.antes ? aCentavos(lineas.find((l) => l.obligacion === x.obligacion)?.saldo ?? 0) : 0);
  const boletas = pagados.filter((x) => !queda(x)).flatMap((x) => lineas.filter((l) => l.obligacion === x.obligacion).map((l) => ({ id: l.trabajador, r: l.r })));
  const operaciones = pagados.flatMap((x) => (x.doc.operacion_id ? [x.doc.operacion_id] : []));
  const suma = pagados.reduce((s, x) => s + aCentavos(x.doc.importe), 0);

  return (
    <>
      <h2 id="pagar-titulo" className="sec" tabIndex={-1}>Pagar</h2>
      {resultados && (
        <div className="caja" ref={panel} tabIndex={-1} aria-label="Resultado de los pagos" role="region">
          <div className="cta-hecho">
            {pagados.length > 0 && <p className="ok-pagina okmsg"><Icono nombre="check" /><span>{pagados.length === 1 ? "1 pago registrado. La deuda baja" : `${pagados.length} pagos registrados. Las deudas bajan`} {formatearBs(suma)}.</span></p>}
            {pagados.length > 0 && <ul className="arq-anul">{pagados.map((x) => <li key={x.obligacion}>{x.nombre}: {numero(x.doc)}, la deuda baja {formatearBs(aCentavos(x.doc.importe))}{x.antes && " (ya estaba registrado; no se pagó otra vez)"}{queda(x) > 0 && `; queda por pagar ${formatearBs(queda(x))}`}</li>)}</ul>}
            {resto.length > 0 && (
              <div role="alert">
                <p className="err"><Icono nombre="circle-alert" />{resto.length === 1 ? "1 pago no se confirmó:" : `${resto.length} pagos no se confirmaron:`}</p>
                <ul className="arq-anul">{resto.map((x) => <li key={x.obligacion}><b>{x.nombre}</b>: {x.motivo}{x.enCuentas && <> <Link href={`/cuentas/${x.obligacion}`}>Abrir en Cuentas</Link></>}</li>)}</ul>
              </div>
            )}
            {pagados.length > 0 && (
              <div className="rep-acciones">
                {porGrupos(operaciones).map((g, i, todos) => (
                  <button key={g[0]} type="button" className="btn" disabled={imp.imprimiendo} onClick={() => void imp.imprimir(g)}>{imp.imprimiendo ? <><Icono nombre="loader-circle" className="spin" />Preparando…</> : <><Icono nombre="receipt-text" />{todos.length > 1 ? `Imprimir recibos ${i * 60 + 1} a ${i * 60 + g.length}` : g.length === 1 ? "Imprimir el recibo" : `Imprimir los ${g.length} recibos`}</>}</button>
                ))}
                {boletas.length > 0 && <ImprimirBoletas boletas={boletas} texto={boletas.length === 1 ? "Imprimir la boleta pagada" : `Imprimir las ${boletas.length} boletas pagadas`} {...cabecera} />}
              </div>
            )}
            <p className="err" role="alert">{imp.error}</p>
            <button type="button" className="btn" onClick={() => volver(() => { setResultados(null); imp.limpiar(); })}>Listo</button>
            {imp.hoja}
          </div>
        </div>
      )}
      {van.length > 0 || paso === "pagando" ? (
        <form className="caja frm" noValidate onSubmit={(e) => { e.preventDefault(); if (revisar()) { setResultados(null); setPaso("confirmar"); } }}>
          <div className="frm-campos">
            <SaleDe id="todos-caja" cajas={cajas} valor={codigo} disabled={paso !== "elegir"} {...marca("todos-caja")} alCambiar={(c) => { setCodigo(c); corregido(); }} />
            {caja?.banco && (
              <div className="field">
                <label htmlFor="todos-respaldo">Cheque o transferencia</label>
                <input id="todos-respaldo" className="input" maxLength={200} autoComplete="off" spellCheck={false} value={comun} readOnly={paso === "pagando"} {...marca("todos-respaldo")} aria-describedby={mal.campo === "todos-respaldo" ? "todos-respaldo-h todos-error" : "todos-respaldo-h"} onChange={(e) => { setComun(e.target.value); corregido(); }} />
                <span id="todos-respaldo-h" className="hint">El mismo número para todos. Si hay un cheque por persona, escríbelo abajo, junto a cada nombre.</span>
              </div>
            )}
          </div>
          {caja?.banco && (
            <fieldset className="cta-linea" disabled={paso === "pagando"}>
              <legend>Número propio de cada persona (opcional)</legend>
              {van.map((l) => (
                <div className="field" key={l.obligacion}>
                  <label htmlFor={`num-${l.obligacion}`}>{l.nombre}</label>
                  <input id={`num-${l.obligacion}`} className="input" maxLength={200} autoComplete="off" spellCheck={false} placeholder={comun} value={propios[l.obligacion] ?? ""} {...marca(`num-${l.obligacion}`)} onChange={(e) => { setPropios((a) => ({ ...a, [l.obligacion]: e.target.value })); corregido(); }} />
                </div>
              ))}
            </fieldset>
          )}
          {caja && falta > 0 && <p className="eg-aviso" role="status"><Icono nombre="triangle-alert" /><span>No alcanza: en {caja.nombre} hay {formatearBs(aCentavos(caja.saldo))} y se necesitan {formatearBs(total)}. Lo que no quepa se rechaza y queda por pagar.</span></p>}
          {fuera.length > 0 && <p className="hint">Fuera, porque su saldo es menor a 0,10 y no cabe en un recibo: {fuera.map((l) => l.nombre).join(", ")}.</p>}
          <p className="err" role="alert" id="todos-error">{mal.error}</p>
          {paso === "confirmar" && caja ? (
            <div className="warn eg-dup cta-confirma" ref={panel} tabIndex={-1} role="group" aria-label="Confirmar los pagos">
              <Icono nombre="triangle-alert" />
              <span>Se registran <b>{van.length === 1 ? "1 pago" : `${van.length} pagos`}</b> por <b className="num">{formatearBs(total)}</b> desde <b>{caja.nombre}</b>, con la fecha de hoy. Cada uno con su recibo de egreso: {van.map((l) => `${l.nombre} ${formatearBs(l.saldo)}`).join("; ")}.</span>
              <button type="button" className="btn btn-primary" onClick={() => void pagar()}>Sí, pagar {formatearBs(total)}</button>
              <button type="button" className="enlace" onClick={() => volver(() => setPaso("elegir"))}>Cancelar</button>
            </div>
          ) : (
            <button type="submit" className="btn btn-primary btn-big" disabled={paso === "pagando"}>
              {paso === "pagando" ? <><Icono nombre="loader-circle" className="spin" />Pagando {avance}…</> : `Pagar a todos (${personas(van.length)}, ${formatearBs(total)})`}
            </button>
          )}
          <p className="saving-note" role="status">{paso === "pagando" ? "Guardando, no cierres la página." : ""}</p>
        </form>
      ) : !resultados && <p className="hint">{fuera.length > 0 ? "Lo que falta es menor a 0,10 y no cabe en un recibo." : "No queda nada por pagar."}</p>}
      {lineas.map((l) => (
        <PagarPersona key={`${l.obligacion}:${tanda}`} obligacion={l.obligacion} nombre={l.nombre} saldo={l.saldo} cajas={cajas} usuario={usuario} bloqueado={paso === "pagando"}
          boleta={<ImprimirBoletas boletas={[{ id: l.trabajador, r: l.r }]} texto="Imprimir boleta" {...cabecera} />} />
      ))}
    </>
  );
}
