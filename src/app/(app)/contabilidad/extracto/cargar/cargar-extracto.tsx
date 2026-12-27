"use client";

import { useEffect, useId, useLayoutEffect, useMemo, useRef, useState, useTransition } from "react";
import { FechaTexto } from "@/components/fecha-texto";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import type { Estado } from "@/lib/accion";
import { aCsvCrudo, leerExtracto, MAX_BYTES, MAX_FILAS } from "@/lib/extracto-csv";
import { formatearFecha } from "@/lib/buscar";
import { dinero } from "@/lib/reportes";
import { aplicarExtracto, revisarExtracto } from "../acciones";
import type { Catalogo } from "../datos";

type Fila = { fecha: string; descripcion: string; numero: string; importe: string; saldo: string };
const VACIA: Fila = { fecha: "", descripcion: "", numero: "", importe: "", saldo: "" };
const celdas = (f: Fila) => [f.fecha, f.descripcion, f.numero, f.importe, f.saldo];
const PREVIA = 20; // renglones que muestra la vista previa: el archivo puede traer 500

// Tres pasos con el mismo contenido: la vista previa lee aquí con la misma función que usa el servidor (lo que se ve es lo que llegará),
// «Revisar» manda todo a la base sin guardar nada y dice cuántos movimientos ya estaban, y «Guardar» solo se habilita tras una revisión
// limpia del mismo contenido: cambiar el archivo o cualquier renglón obliga a revisar de nuevo, igual que la importación del plan.
export function CargarExtracto({ bancos, caja }: { bancos: Catalogo[]; caja: string }) {
  const id = useId();
  const [elegida, setElegida] = useState(caja);
  const [modo, setModo] = useState<"archivo" | "mano">("archivo");
  const [archivo, setArchivo] = useState<File | null>(null);
  const [textoArchivo, setTextoArchivo] = useState("");
  const [filas, setFilas] = useState<Fila[]>([{ ...VACIA }]);
  const [revisado, setRevisado] = useState<string | null>(null);
  const [estado, setEstado] = useState<Estado>({});
  const [pendiente, empezar] = useTransition();
  const [tanda, setTanda] = useState(""); // distingue dos cargas a mano iguales; la misma mientras no se guarde, para que un reintento no repita
  // Next oculta la pantalla en vez de desmontarla: al volver, la cuenta es otra vez la del enlace y hay que revisar de nuevo.
  useLayoutEffect(() => () => { setElegida(caja); setRevisado(null); setEstado({}); }, [caja]);
  const entrada = useRef<HTMLInputElement>(null);
  const err = useRef<HTMLParagraphElement>(null);
  useEffect(() => { if (estado.error) err.current?.focus(); }, [estado]);

  const contenido = modo === "archivo" ? textoArchivo : filas.some((f) => celdas(f).some((v) => v.trim())) ? aCsvCrudo(filas.map(celdas)) : "";
  const vista = useMemo(() => {
    if (!contenido.trim()) return { leido: null, motivo: "" };
    try { return { leido: leerExtracto(contenido, modo === "mano"), motivo: "" }; }
    catch (e) { return { leido: null, motivo: e instanceof Error ? e.message : "No se pudo leer lo escrito." }; }
  }, [contenido, modo]);
  const leido = vista.leido;
  const forma = leido?.errores ?? [];
  const listo = !!leido && forma.length === 0 && !!elegida;
  const cambio = () => { setRevisado(null); setEstado({}); };

  const cambiarFila = (i: number, k: keyof Fila, v: string) => { setFilas(filas.map((f, j) => (j === i ? { ...f, [k]: v } : f))); cambio(); };

  const leerArchivo = async (f: File | null) => {
    setArchivo(f);
    setTextoArchivo("");
    if (!f) { cambio(); return; }
    if (/\.xlsx?$/i.test(f.name)) { setEstado({ error: "Eso es un archivo de Excel. En Excel usa «Guardar como» y elige «CSV UTF-8 (delimitado por comas)»." }); return; }
    if (f.size > MAX_BYTES) { setEstado({ error: `El archivo pesa ${Math.ceil(f.size / 1024)} KB y el máximo es ${MAX_BYTES / 1024} KB.` }); return; }
    try {
      const t = await f.text();
      if (t.includes("\uFFFD")) { setEstado({ error: "El archivo no está en UTF-8. En Excel usa «Guardar como» y elige «CSV UTF-8»." }); return; }
      setTextoArchivo(t);
    } catch {
      setEstado({ error: "No se pudo leer el archivo. Elige otro." });
      return;
    }
    cambio();
  };

  const enviar = (aplicar: boolean) => empezar(async () => {
    if (!contenido.trim()) { setEstado({ error: "Elige el archivo CSV o escribe los movimientos a mano." }); return; }
    // Lo que se guarda es exactamente lo que se vio: si el archivo o los renglones cambiaron después de revisar, hay que revisar de nuevo.
    if (aplicar && revisado !== contenido) { setEstado({ error: "El contenido cambió desde que lo revisaste. Revisa de nuevo antes de guardar." }); return; }
    const datos = new FormData();
    datos.set("caja", elegida);
    datos.set("origen", modo === "archivo" ? (archivo?.name ?? "") : "");
    datos.set("contenido", contenido);
    if (modo === "mano") datos.set("tanda", tanda);
    let r: Estado;
    try {
      r = await (aplicar ? aplicarExtracto : revisarExtracto)(datos);
    } catch (e) {
      unstable_rethrow(e); // redirect() de exigirRol (sesión vencida): Next debe navegar, no es un fallo de red
      r = { error: "No hay conexión con el servidor. Lo escrito se conserva; intenta de nuevo." };
    }
    setEstado(r);
    if (r.error) return;
    if (aplicar) {
      setRevisado(null); setArchivo(null); setTextoArchivo(""); setFilas([{ ...VACIA }]); setTanda(crypto.randomUUID());
      if (entrada.current) entrada.current.value = "";
    } else setRevisado(contenido);
  });

  return (
    <form className="frm" aria-busy={pendiente} onSubmit={(e) => { e.preventDefault(); enviar(false); }}>
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={`${id}c`}>Cuenta de banco</label>
          <select id={`${id}c`} className="input" required disabled={pendiente} value={elegida} onChange={(e) => { setElegida(e.target.value); cambio(); }}>
            {bancos.map((b) => <option key={b.id} value={b.id}>{b.codigo} · {b.nombre}{b.numero_cuenta ? ` · ${b.numero_cuenta}` : ""}</option>)}
          </select>
        </div>

        <fieldset className="eg-ben">
          <legend>Cómo lo traes</legend>
          <div className="eg-modo">
          <label><input type="radio" name={`${id}m`} checked={modo === "archivo"} disabled={pendiente} onChange={() => { setModo("archivo"); cambio(); }} /><span>Archivo CSV del banco</span></label>
          <label><input type="radio" name={`${id}m`} checked={modo === "mano"} disabled={pendiente} onChange={() => { setModo("mano"); setTanda((t) => t || crypto.randomUUID()); cambio(); }} /><span>Escribirlo a mano</span></label>
          </div>
        </fieldset>

        {modo === "archivo" && (
          <div className="field">
            <label htmlFor={`${id}f`}>Archivo CSV</label>
            <input ref={entrada} id={`${id}f`} type="file" accept=".csv,text/csv" className="input" aria-describedby={`${id}a`} disabled={pendiente} onClick={(e) => { e.currentTarget.value = ""; }} onChange={(e) => void leerArchivo(e.target.files?.[0] ?? null)} />
            <span id={`${id}a`} className="hint">
              En Excel: Guardar como → CSV UTF-8. Hasta {MAX_BYTES / 1024} KB y {MAX_FILAS} movimientos.
              Columnas: <span className="mono">fecha;descripcion;numero_operacion;importe;saldo</span>.{" "}
              <Link href="/contabilidad/extracto/cargar/plantilla">Bajar la plantilla</Link> con movimientos de ejemplo.
            </span>
          </div>
        )}
      </div>

      {modo === "mano" && (
        <div className="field ext-mano">
          <span className="hint">Un renglón por movimiento. El importe va con signo: lo que entra en positivo, lo que sale en negativo. El saldo es el que dice el banco.</span>
          <div className="recent" tabIndex={0} role="region" aria-label="Movimientos escritos a mano">
            <table className="tbl">
              <thead>
                <tr>
                  <th scope="col">Fecha</th><th scope="col">Descripción</th><th scope="col">Nº operación</th>
                  <th scope="col" className="num">Importe</th><th scope="col" className="num">Saldo</th><th scope="col"><span className="sr">Quitar</span></th>
                </tr>
              </thead>
              <tbody>
                {filas.map((f, i) => (
                  <tr key={i}>
                    <td><FechaTexto className="input" aria-label={`Fecha del renglón ${i + 1}`} value={f.fecha} disabled={pendiente} onChange={(e) => cambiarFila(i, "fecha", e.target.value)} /></td>
                    <td><input type="text" className="input" aria-label={`Descripción del renglón ${i + 1}`} value={f.descripcion} maxLength={200} disabled={pendiente} onChange={(e) => cambiarFila(i, "descripcion", e.target.value)} /></td>
                    <td><input type="text" className="input" aria-label={`Número de operación del renglón ${i + 1}`} value={f.numero} maxLength={60} disabled={pendiente} onChange={(e) => cambiarFila(i, "numero", e.target.value)} /></td>
                    <td><input type="text" inputMode="decimal" className="input num" aria-label={`Importe del renglón ${i + 1}`} value={f.importe} disabled={pendiente} onChange={(e) => cambiarFila(i, "importe", e.target.value)} /></td>
                    <td><input type="text" inputMode="decimal" className="input num" aria-label={`Saldo del renglón ${i + 1}`} value={f.saldo} disabled={pendiente} onChange={(e) => cambiarFila(i, "saldo", e.target.value)} /></td>
                    <td>{filas.length > 1 && <button type="button" className="enlace enlace-peligro" aria-label={`Quitar el renglón ${i + 1}`} disabled={pendiente} onClick={() => { setFilas(filas.filter((_, j) => j !== i)); cambio(); }}>Quitar</button>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <button type="button" className="btn" disabled={pendiente || filas.length >= MAX_FILAS} onClick={() => { setFilas([...filas, { ...VACIA }]); cambio(); }}>
            Agregar renglón
          </button>
        </div>
      )}

      {vista.motivo && <p className="err" role="alert"><Icono nombre="circle-alert" />{vista.motivo}</p>}
      {!!forma.length && (
        <div className="warn" role="alert">
          <Icono nombre="triangle-alert" />
          <span>Corrige {forma.length === 1 ? "el error" : `los ${forma.length} errores`} de forma antes de revisar: nada se manda a la base así.</span>
        </div>
      )}
      {!!forma.length && <ul className="cfg-detalle">{forma.map((d, i) => <li key={i}>{d}</li>)}</ul>}

      {leido && forma.length === 0 && (
        <section aria-label="Vista previa de lo leído">
          <h2 className="sec">{leido.filas.length === 1 ? "1 movimiento leído" : `${leido.filas.length} movimientos leídos`}</h2>
          <div className="recent" tabIndex={0} role="region" aria-label="Vista previa de los movimientos">
            <table className="tbl">
              <thead>
                <tr>
                  <th scope="col">Fecha</th><th scope="col">Descripción</th><th scope="col">Nº operación</th>
                  <th scope="col" className="num">Entrada</th><th scope="col" className="num">Salida</th><th scope="col" className="num">Saldo</th>
                </tr>
              </thead>
              <tbody>
                {leido.filas.slice(0, PREVIA).map((f, i) => (
                  <tr key={i}>
                    <td className="num">{formatearFecha(f.fecha)}</td>
                    <td className="cut">{f.descripcion}</td>
                    <td className="num">{f.numero_operacion ?? "—"}</td>
                    <td className="num">{f.importe > 0 ? dinero(f.importe) : "—"}</td>
                    <td className="num">{f.importe < 0 ? dinero(-f.importe) : "—"}</td>
                    <td className="num">{f.saldo === null ? "—" : dinero(f.saldo)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {leido.filas.length > PREVIA && <p className="hint">Se muestran los primeros {PREVIA}; al guardar entran los {leido.filas.length}.</p>}
          <p className="hint">Revisa los importes contra el extracto del banco antes de continuar.</p>
        </section>
      )}

      <div className="frm-pie">
        <button type="submit" className="btn" disabled={pendiente || !listo}>
          {pendiente ? (<><Icono nombre="loader-circle" className="spin" />Procesando…</>) : "Revisar"}
        </button>
        <button type="button" className="btn btn-primary" disabled={pendiente || revisado !== contenido} onClick={() => enviar(true)}>
          Guardar movimientos
        </button>
        <p role="status" className={estado.ok && estado.detalle?.length ? "avisomsg" : "okmsg"}>
          {estado.ok && !estado.error && <><Icono nombre={estado.detalle?.length ? "circle-alert" : "check"} /><span>{estado.ok}</span></>}
        </p>
        <p ref={err} tabIndex={-1} role="alert" className="err">{estado.error && <><Icono nombre="circle-alert" /><span>{estado.error}</span></>}</p>
      </div>
      {!!estado.detalle?.length && <ul className="cfg-detalle">{estado.detalle.map((d, i) => <li key={i}>{d}</li>)}</ul>}
    </form>
  );
}
