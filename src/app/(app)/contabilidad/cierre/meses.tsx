"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";
import { escribe, type Rol } from "@/lib/menu";
import { cambiarMes, releerCierre } from "./acciones";
import type { Cierre, EstadoMes, Mes } from "./datos";

const ESTADOS: Record<EstadoMes, { texto: string; clase: string }> = {
  abierto: { texto: "Abierto", clase: "etq etq-ok" },
  en_revision: { texto: "En revisión", clase: "etq etq-aviso" },
  cerrado: { texto: "Cerrado", clase: "etq" },
};
const nombreMes = (iso: string) => {
  const t = new Date(`${iso}T12:00:00Z`).toLocaleDateString("es-BO", { month: "long", year: "numeric", timeZone: "UTC" });
  return t.charAt(0).toUpperCase() + t.slice(1);
};
type Cambio = { mes: Mes; a: EstadoMes; boton: string; titulo: string };
const cambioDe = (mes: Mes, a: EstadoMes): Cambio => {
  const nombre = nombreMes(mes.fecha_inicio).toLowerCase();
  if (a === "en_revision") return { mes, a, boton: "Pasar a revisión", titulo: `Pasar ${nombre} a revisión` };
  if (a === "cerrado") return { mes, a, boton: "Cerrar el mes", titulo: `Cerrar ${nombre}` };
  return mes.estado === "cerrado" ? { mes, a, boton: "Reabrir el mes", titulo: `Reabrir ${nombre}` } : { mes, a, boton: "Volver a abrir", titulo: `Volver a abrir ${nombre}` };
};

export function Meses({ rol, inicial }: { rol: Rol; inicial: Cierre }) {
  const [cierre, setCierre] = useState(inicial);
  const [alDia, setAlDia] = useState(true);
  const [cambio, setCambio] = useState<Cambio | null>(null);

  async function releer() {
    try {
      const r = await releerCierre(cierre.anio);
      if (r.ok) setCierre(r.cierre);
      setAlDia(r.ok);
    } catch (e) {
      unstable_rethrow(e);
      setAlDia(false);
    }
  }

  // Al montar y cuando Next vuelve a mostrar la pantalla oculta (p. ej. tras contabilizar lo pendiente).
  useEffect(() => {
    void releer(); // eslint-disable-line react-hooks/set-state-in-effect -- el estado cambia al llegar la respuesta del servidor
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const boton = (mes: Mes, a: EstadoMes) => {
    const c = cambioDe(mes, a);
    return <button type="button" className="btn" aria-label={`${c.boton}: ${nombreMes(mes.fecha_inicio)}`} onClick={() => setCambio(c)}>{c.boton}</button>;
  };

  return (
    <>
      <p className="hint">Con el mes <b>en revisión</b> o <b>cerrado</b> no se registra ni se anula nada con fecha de ese mes: ni cobros, ni pagos, ni asientos.
        De revisión se puede volver a abrir; un mes cerrado se reabre con motivo.</p>
      {cierre.anios.length > 1 && (
        <nav aria-label="Gestión" className="rep-tabs">
          {cierre.anios.map((a) => <Link key={a} href={`/contabilidad/cierre?anio=${a}`} aria-current={a === cierre.anio ? "page" : undefined}>{a}</Link>)}
        </nav>
      )}
      {!alDia && <p className="err" role="alert"><Icono nombre="circle-alert" /><span>No se pudo leer el estado: puede estar desactualizado. <button type="button" className="enlace" onClick={() => void releer()}>Volver a leer</button></span></p>}
      {cierre.periodos.length === 0 ? <p className="hint">La gestión {cierre.anio} no está abierta.</p> : (
        <ul className="cie-meses">
          {cierre.periodos.map((m) => (
            <li key={m.id}>
              <span className="cie-mes">{nombreMes(m.fecha_inicio)}{m.fecha_inicio <= cierre.hoy && cierre.hoy <= m.fecha_fin && <small>mes en curso</small>}</span>
              <span className={ESTADOS[m.estado].clase}>{ESTADOS[m.estado].texto}</span>
              <span className="cie-falta">
                {m.fecha_inicio > cierre.hoy && <span className="hint">Todavía no empieza.</span>}
                {m.pendientes > 0 && (
                  <>
                    <Icono nombre="triangle-alert" />
                    <span>No se puede cerrar: {m.pendientes} {m.pendientes === 1 ? "operación sin asiento" : "operaciones sin asiento"}.{" "}
                      {!escribe(rol) ? null : m.estado === "abierto" ? <Link href={`/contabilidad?desde=${m.fecha_inicio}&hasta=${m.fecha_fin < cierre.hoy ? m.fecha_fin : cierre.hoy}`}>Contabilizarlas</Link>
                        : "Para contabilizarlas, vuelve a abrirlo."}</span>
                  </>
                )}
                {m.planillas.length > 0 && (
                  <>
                    <Icono nombre="triangle-alert" />
                    <span>{m.planillas.join(" ")}{escribe(rol) && <> <Link href="/contabilidad/planillas">Ir a Planillas</Link></>}</span>
                  </>
                )}
              </span>
              {escribe(rol) && <span className="cie-acciones">
                {m.estado === "abierto" && m.fecha_inicio <= cierre.hoy && boton(m, "en_revision")}
                {m.estado === "en_revision" && <>{m.pendientes === 0 && m.fecha_inicio <= cierre.hoy && boton(m, "cerrado")}{boton(m, "abierto")}</>}
                {m.estado === "cerrado" && boton(m, "abierto")}
              </span>}
            </li>
          ))}
        </ul>
      )}
      <Dialogo cambio={cambio} hoy={cierre.hoy} alCerrar={() => setCambio(null)} alCambiar={() => void releer()} />
    </>
  );
}

// No se cierra con la petición en curso; al cerrarse se relee la lista, también tras un error (otro puesto pudo cambiar el mes).
function Dialogo({ cambio, hoy, alCerrar, alCambiar }: { cambio: Cambio | null; hoy: string; alCerrar: () => void; alCambiar: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  const ocupadoRef = useRef(false);
  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (cambio && !d.open) d.showModal();
    if (!cambio && d.open) d.close();
  }, [cambio]);
  function cerrado() {
    if (ocupadoRef.current) { ref.current?.showModal(); return; }
    alCerrar();
    alCambiar();
    // El botón que abrió el diálogo pudo desaparecer: el foco no se pierde en BODY.
    setTimeout(() => { if (!document.activeElement || document.activeElement === document.body || !document.activeElement.isConnected) document.getElementById("main")?.focus(); }, 300);
  }
  return (
    <dialog ref={ref} className="dlg-anular" onClose={cerrado} aria-labelledby="cie-dlg-t"
      onCancel={(e) => { if (ocupadoRef.current) e.preventDefault(); }} onKeyDown={(e) => { if (e.key === "Escape" && ocupadoRef.current) e.preventDefault(); }}>
      {cambio && <Contenido key={`${cambio.mes.id}-${cambio.a}`} cambio={cambio} hoy={hoy} alCerrar={alCerrar} ocupadoRef={ocupadoRef} />}
    </dialog>
  );
}

function Contenido({ cambio, hoy, alCerrar, ocupadoRef }: { cambio: Cambio; hoy: string; alCerrar: () => void; ocupadoRef: React.RefObject<boolean> }) {
  const { mes, a } = cambio;
  const reabrir = mes.estado === "cerrado";
  const enCurso = mes.fecha_inicio <= hoy && hoy <= mes.fecha_fin;
  const [motivo, setMotivo] = useState("");
  const [error, setError] = useState("");
  const [pendiente, empezar] = useTransition();
  const idMotivo = useId();
  useEffect(() => {
    ocupadoRef.current = pendiente;
    return () => { ocupadoRef.current = false; };
  }, [pendiente, ocupadoRef]);

  function confirmar() {
    setError("");
    empezar(async () => {
      try {
        const r = await cambiarMes(mes.id, a, motivo, reabrir);
        if (r.ok) { ocupadoRef.current = false; alCerrar(); }
        else setError(r.error);
      } catch (e) {
        unstable_rethrow(e);
        setError("No hay conexión con el servidor. Cierra y revisa la lista antes de repetirlo.");
      }
    });
  }

  return (
    <form className="dlg-cuerpo" onSubmit={(e) => { e.preventDefault(); confirmar(); }} aria-busy={pendiente}>
      <h2 id="cie-dlg-t" className="sec">{cambio.titulo}</h2>
      <p>Del {formatearFecha(mes.fecha_inicio)} al {formatearFecha(mes.fecha_fin)}.</p>
      {a !== "abierto" && enCurso && (
        <p className="eg-aviso"><Icono nombre="triangle-alert" /><span>Es el mes en curso: hasta que se vuelva a abrir nadie podrá cobrar, pagar, registrar asientos ni anular nada.</span></p>
      )}
      {a === "en_revision" && mes.pendientes > 0 && (
        <p className="eg-aviso"><Icono nombre="triangle-alert" /><span>Tiene operaciones sin asiento: en revisión no se pueden contabilizar ni cerrar.</span></p>
      )}
      {a !== "abierto" && mes.planillas.length > 0 && (
        <p className="eg-aviso"><Icono nombre="triangle-alert" /><span>{mes.planillas.join(" ")} Con el mes en revisión o cerrado no se pueden aprobar.</span></p>
      )}
      {a === "cerrado" && mes.sin_cerrar_antes > 0 && mes.sin_cerrar_desde && (
        <p className="eg-aviso"><Icono nombre="triangle-alert" /><span>{mes.sin_cerrar_antes === 1 ? "Queda 1 mes anterior sin cerrar" : `Quedan ${mes.sin_cerrar_antes} meses anteriores sin cerrar`} (el más antiguo, {nombreMes(mes.sin_cerrar_desde).toLowerCase()}). Se puede cerrar este igual.</span></p>
      )}
      {a === "cerrado" && <p className="hint">Reabrirlo después pide un motivo.</p>}
      {reabrir && (
        <div className="field">
          <label htmlFor={idMotivo}>Motivo para reabrirlo</label>
          <textarea id={idMotivo} className="input anu-motivo" rows={2} maxLength={300} autoComplete="off" value={motivo} disabled={pendiente} onChange={(e) => setMotivo(e.target.value)} />
        </div>
      )}
      <p role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>
      <div className="dlg-botones">
        <button type="button" className="btn" onClick={alCerrar} disabled={pendiente} autoFocus={!reabrir}>Volver</button>
        <button type="submit" className="btn btn-primary" disabled={pendiente}>{pendiente ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : cambio.boton}</button>
      </div>
    </form>
  );
}
