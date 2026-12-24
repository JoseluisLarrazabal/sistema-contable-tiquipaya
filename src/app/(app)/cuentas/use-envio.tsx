"use client";

import { useEffect, useId, useReducer, useRef, useState } from "react";
import Link from "next/link";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { salir } from "@/lib/acciones-sesion";
import { INICIAL, siguiente } from "@/lib/envio-estado";
import { almacenDeSesion, borrarPendiente, guardarPendiente, leerPendiente, type Referencia } from "@/lib/envio-pendiente";
import type { Doc, RespuestaConsulta, RespuestaDoc } from "./acciones";

// El envío con clave que comparten la deuda nueva, el cobro o pago, la rendición o condonación y el inventario (venta, compra, existencia inicial). Las fases son las de src/lib/envio-estado.ts.
// La clave se conserva en los reintentos (también en sessionStorage, para sobrevivir a una recarga) hasta preguntar al servidor por ella.

// Lo que la pantalla necesita saber de lo que se guardó, sea un recibo o un asiento.
type DocBase = Pick<Doc, "operacion_id" | "importe" | "anulado"> & Partial<Pick<Doc, "movimiento_id" | "serie" | "numero" | "asiento_numero">>;

type Opciones<E extends Record<string, string>, D extends DocBase> = {
  llave: string; // de sessionStorage: una por documento (la de una ficha lleva el id de la deuda)
  usuario: string;
  vacia: E;
  que: string; // «la deuda», «el cobro»…
  // reintento: el envío ya salió una vez y no se compara con datos que quizá ya lo incluyen (el saldo); decide la base.
  validar: (f: E, reintento: boolean) => { ok: true } | { ok: false; campo: string; error: string };
  registrar: (clave: string, f: E) => Promise<RespuestaDoc<D>>;
  consultar: (clave: string, f: E) => Promise<RespuestaConsulta<D>>;
  alRegistrar?: (doc: D) => void;
  alRechazar?: () => void; // los datos pudieron cambiar en otro puesto: releerlos
  alRestaurar?: (persona: Referencia | null, entrada: E) => void;
  trasDescartar: string; // campo que recibe el foco al descartar
  enfocar?: Record<string, () => void>; // campos que no se enfocan por id
};

export function useEnvio<E extends Record<string, string>, D extends DocBase = Doc>(o: Opciones<E, D>) {
  const base = useId();
  const [f, setF] = useState<E>(o.vacia);
  const [est, dispatch] = useReducer(siguiente, INICIAL);
  const [doc, setDoc] = useState<D | null>(null);
  // Lo que no se registró por sesión vencida y se sigue editando: se guarda cada cambio. «vencida» además ofrece volver a entrar.
  const [borrador, setBorrador] = useState<"vencida" | "recuperado" | null>(null);
  const sinSesion = borrador === "vencida";
  const clave = useRef<string | null>(null); // una por documento pretendido: se renueva si cambia algo
  const enviado = useRef<E>(o.vacia); // lo que viajó con la clave: la consulta lo necesita aunque el estado aún no se haya repintado
  const enVuelo = useRef(false);
  const referencia = useRef<Referencia | null>(null); // la persona elegida, para mostrarla si se restaura el envío
  const foco = useRef<string | null>(null); // campo a enfocar después del próximo render (antes puede seguir deshabilitado)
  const fase = est.fase;
  const falla = est.fase === "edicion" || est.fase === "pendiente" ? est.falla : null;
  const consulta = est.fase === "pendiente" ? est.consulta : null;
  const editable = fase === "edicion";
  const id = (campo: string) => `${base}-${campo}`;
  const puede = `${o.que.charAt(0).toUpperCase()}${o.que.slice(1)} puede haberse guardado`;

  useEffect(() => {
    const campo = foco.current;
    if (!campo) return;
    const propio = o.enfocar?.[campo];
    if (propio) propio();
    else {
      const el = document.getElementById(id(campo)) as HTMLInputElement | null;
      if (el?.disabled) return; // sigue deshabilitado: se reintenta en el próximo render
      (el ?? document.getElementById(id("falla")))?.focus();
    }
    foco.current = null;
  });

  useEffect(() => {
    if (borrador) guardarPendiente(almacenDeSesion(), o.llave, { usuario: o.usuario, clave: clave.current ?? crypto.randomUUID(), entrada: f, aceptado: false, persona: referencia.current, editable: true });
  }, [borrador, f, o.llave, o.usuario]);

  function poner(cambio: Partial<E>) {
    clave.current = null; // otros datos = otro documento
    dispatch({ t: "edita" });
    setF((a) => ({ ...a, ...cambio }));
  }

  function registrado(d: D) {
    borrarPendiente(almacenDeSesion(), o.llave);
    setDoc(d);
    dispatch({ t: "registrado", hecho: { operacion_id: d.operacion_id ?? d.movimiento_id ?? "", serie: d.serie ?? "", numero: d.numero ?? d.asiento_numero ?? 0, total: Number(d.importe), anulado: d.anulado } });
    o.alRegistrar?.(d);
  }

  // Solo «no registrado» permite descartar: sin respuesta no se sabe nada.
  async function consultar() {
    if (!clave.current) return;
    dispatch({ t: "consultando" });
    try {
      const r = await o.consultar(clave.current, enviado.current);
      if (!r.ok) {
        if (r.motivo === "sesion") dispatch({ t: "consulta", consulta: "entrar", falla: { texto: `Tu sesión terminó o tu cuenta ya no tiene acceso. ${puede}: al volver a entrar, esta pantalla lo comprueba.`, sesion: true } });
        else dispatch({ t: "consulta", consulta: "sin_respuesta" });
      } else if (r.doc) registrado(r.doc);
      else dispatch({ t: "consulta", consulta: "no_registrado" });
    } catch (e) {
      unstable_rethrow(e);
      dispatch({ t: "consulta", consulta: "sin_respuesta" });
    }
  }

  function sinRespuesta(texto: string) {
    dispatch({ t: "sin_respuesta", falla: { texto: `${texto} ${puede}.` } });
    foco.current = "reintentar";
    void consultar();
  }

  // cambio: lo que se decide al enviar (p. ej. confirmar la tasa) y viaja con la entrada.
  async function enviar(cambio?: Partial<E>) {
    if (enVuelo.current || (fase !== "edicion" && fase !== "pendiente")) return;
    const entrada = { ...f, ...cambio };
    if (cambio) setF(entrada);
    const v = o.validar(entrada, fase === "pendiente");
    if (!v.ok) {
      const campo = fase === "pendiente" ? undefined : v.campo; // pendiente: los campos están bloqueados
      dispatch({ t: "falla", falla: { texto: v.error, campo } });
      foco.current = campo ?? "falla";
      return;
    }
    const desdePendiente = fase === "pendiente";
    enVuelo.current = true;
    setBorrador(null);
    dispatch({ t: "envia" });
    clave.current ??= crypto.randomUUID();
    enviado.current = entrada;
    // Antes de enviar: si la respuesta se pierde y la pestaña se recarga, la clave sigue disponible para preguntar por ella.
    guardarPendiente(almacenDeSesion(), o.llave, { usuario: o.usuario, clave: clave.current, entrada, aceptado: false, persona: referencia.current });
    let r: RespuestaDoc<D>;
    try {
      r = await o.registrar(clave.current, entrada);
    } catch (e) {
      enVuelo.current = false;
      unstable_rethrow(e); // redirect() de la sesión: Next debe navegar, no es un corte de red
      return sinRespuesta("No hay respuesta del servidor.");
    }
    enVuelo.current = false;
    if (r.ok) return registrado(r.doc);
    if (r.motivo === "servicio") return sinRespuesta("El servicio no respondió.");
    if (desdePendiente && (r.motivo === "sesion" || r.motivo === "permiso")) {
      // El envío anterior pudo haberse registrado: no se descarta nada; se vuelve a entrar y la pantalla lo comprueba con la misma clave.
      dispatch({ t: "sin_respuesta", falla: { texto: `${r.motivo === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso." : "Tu cuenta ya no tiene permiso para registrar."} ${puede}: al volver a entrar, esta pantalla lo comprueba.`, sesion: true } });
      dispatch({ t: "consulta", consulta: "entrar" });
      return;
    }
    if (r.motivo === "sesion") {
      // No se registró, pero lo guardado no se borra: al volver a entrar con la misma cuenta, la pantalla recupera el formulario.
      setBorrador("vencida");
      dispatch({ t: "rechazado", falla: { texto: "Tu sesión terminó o tu cuenta ya no tiene acceso. Lo que escribiste se conserva: vuelve a entrar con la misma cuenta.", sesion: true } });
    } else {
      borrarPendiente(almacenDeSesion(), o.llave); // el servidor respondió: este envío no se registró
      // «sin_tasa» no es un campo del formulario: marca que junto al mensaje va el enlace al tipo de cambio.
      const campo = r.motivo === "entrada" ? r.campo : r.motivo === "sin_tasa" ? "sin_tasa" : undefined;
      dispatch({ t: "rechazado", falla: { texto: r.mensaje ?? "No se pudo registrar.", campo } });
      foco.current = campo && r.motivo === "entrada" ? campo : "falla";
    }
    if (r.motivo === "negocio" || r.motivo === "sin_tasa") o.alRechazar?.();
  }

  function limpiar() {
    setBorrador(null);
    borrarPendiente(almacenDeSesion(), o.llave);
    clave.current = null;
  }
  function descartar() {
    limpiar();
    dispatch({ t: "descarta" });
    foco.current = o.trasDescartar;
  }
  function nuevo() {
    limpiar();
    dispatch({ t: "nuevo" });
    setDoc(null);
    setF(o.vacia);
    referencia.current = null;
  }

  // Al montar (y cuando Next vuelve a mostrar la pantalla oculta): con un envío sin respuesta, a preguntar por su clave; si la pantalla es nueva y
  // quedó un envío guardado de este usuario, se restaura.
  /* eslint-disable react-hooks/set-state-in-effect -- sessionStorage solo existe en el navegador: no se puede leer al renderizar sin romper la hidratación */
  useEffect(() => {
    if (est.fase === "pendiente") {
      void consultar();
      return;
    }
    if (clave.current) return; // un envío en curso o algo ya registrado en esta pantalla
    const p = leerPendiente(almacenDeSesion(), o.llave, o.usuario, o.vacia, Object.keys(o.vacia)); // un campo agregado después no descarta el envío
    if (!p) return;
    clave.current = p.clave;
    enviado.current = p.entrada;
    referencia.current = p.persona;
    setF(p.entrada);
    o.alRestaurar?.(p.persona, p.entrada);
    if (p.editable) {
      setBorrador("recuperado");
      dispatch({ t: "falla", falla: { texto: `No se guardó ${o.que}: tu sesión había terminado. Revisa los datos y vuelve a registrar.` } });
      foco.current = "falla";
      return;
    }
    dispatch({ t: "restaura", falla: { texto: `Esta pantalla se cerró o se recargó mientras se guardaba ${o.que}. Se comprueba si quedó guardado.` } });
    foco.current = "reintentar";
    void consultar();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  /* eslint-enable react-hooks/set-state-in-effect */

  const invalido = (campo: string) => falla?.campo === campo || undefined;
  return {
    f, setF, poner, fase, falla, consulta, doc, editable, id, enviar, consultar, descartar, nuevo, sinSesion,
    recordar: (p: Referencia | null) => { referencia.current = p; },
    invalido,
    desc: (campo: string, ayuda?: string) => [ayuda, invalido(campo) && id("falla")].filter(Boolean).join(" ") || undefined,
  };
}

export type Envio = ReturnType<typeof useEnvio<Record<string, string>>>;

// Pie de los tres formularios: el error, el envío sin respuesta (reintentar, volver a revisar, descartar) o el botón de registrar.
export function PieEnvio({ envio, boton, bloqueado }: { envio: Pick<Envio, "fase" | "falla" | "consulta" | "id" | "enviar" | "consultar" | "descartar" | "sinSesion">; boton: string; bloqueado?: boolean }) {
  const { fase, falla, consulta, id } = envio;
  return (
    <div className="frm-todo cta-pie">
      <div className="err" role="alert" id={id("falla")} tabIndex={-1}>
        {falla && (
          <>
            <Icono nombre="circle-alert" />
            <span>{falla.texto}{falla.campo === "sin_tasa" && <> <Link href="/configuracion/cambio" className="enlace">Registrar la tasa</Link></>}</span>
          </>
        )}
      </div>
      {/* Sin <form>: este pie va dentro del formulario de la pantalla, y un envío anidado volvería a registrar. */}
      {(falla?.sesion || envio.sinSesion) && <button type="button" className="enlace" onClick={() => void salir()}>Salir y entrar de nuevo</button>}
      {fase === "pendiente" ? (
        <div className="pend">
          <p role="status">{consulta === "revisando" ? "Comprobando con el servidor si quedó guardado…"
            : consulta === "no_registrado" ? "El servidor confirma que no se guardó. Puedes reintentar o descartarlo."
            : consulta === "entrar" ? "Entra de nuevo con la misma cuenta: se comprobará solo."
            : "No se pudo comprobar si quedó guardado. Vuelve a revisar antes de reintentar; con la misma clave no se duplica."}</p>
          {consulta !== "entrar" && (
            <>
              <button type="button" id={id("reintentar")} className="btn btn-primary btn-big" aria-describedby={id("falla")} disabled={consulta === "revisando"} onClick={() => void envio.enviar()}>Reintentar</button>
              {consulta === "no_registrado" && <button type="button" className="btn" onClick={envio.descartar}>Descartar</button>}
              {consulta === "sin_respuesta" && <button type="button" className="btn" onClick={() => void envio.consultar()}>Volver a revisar</button>}
            </>
          )}
        </div>
      ) : (
        <button type="submit" className="btn btn-primary btn-big" disabled={fase === "enviando" || bloqueado} aria-describedby={id("falla")}>
          {fase === "enviando" ? <><Icono nombre="loader-circle" className="spin" />Guardando…</> : boton}
        </button>
      )}
      <p className="saving-note" role="status">{fase === "enviando" ? "Guardando, no cierres la página." : ""}</p>
    </div>
  );
}
