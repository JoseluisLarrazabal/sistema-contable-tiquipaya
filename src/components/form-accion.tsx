"use client";

import { createContext, useContext, useEffect, useId, useLayoutEffect, useRef, useState, useTransition } from "react";
import { unstable_rethrow, useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import type { Estado } from "@/lib/accion";

// Error de un campo concreto (Invalida con `campo`): el campo lo pinta junto a sí con useCampo/ErrorCampo y el pie no lo repite.
// `base` es el useId del formulario: dos formularios de la misma página con un campo del mismo nombre no repiten el id del error.
const CtxCampo = createContext<{ campo?: string; error?: string; base?: string }>({});
export const idErrorCampo = (base: string | undefined, name: string) => `${base ?? ""}err-${name}`;
export function useCampo(name: string) {
  const c = useContext(CtxCampo);
  const activo = c.campo === name && !!c.error;
  return { invalido: activo, idError: idErrorCampo(c.base, name), error: activo ? c.error : undefined };
}
export function ErrorCampo({ name }: { name: string }) {
  const { idError, error } = useCampo(name);
  return <p id={idError} role="alert" className="err">{error && <><Icono nombre="circle-alert" /><span>{error}</span></>}</p>;
}

// Envía con onSubmit y no con action={}: así React no borra lo escrito cuando la base rechaza el dato.
export const AVISO_PAGINA = "aviso-pagina";
export const ACCION_TERMINADA = "accion-terminada";

export function FormAccion({ accion, boton, children, ancho, aviso, deshabilitado, alGuardar, secundario, peligro }: {
  accion: (f: FormData) => Promise<Estado>;
  boton: React.ReactNode;
  children?: React.ReactNode;
  ancho?: boolean;
  alGuardar?: () => void; // se llama tras un guardado correcto (p. ej. para volver a armar un formulario con estado propio)
  deshabilitado?: boolean; // el botón queda bloqueado mientras el formulario no esté completo (p. ej. un reparto que no cuadra)
  peligro?: boolean; // anula o da de baja: botón rojo
  secundario?: boolean; // una acción de fila (quitar) no compite con el botón principal de la página
  aviso?: boolean; // el éxito se anuncia en <AvisoPagina/> (fuera de la fila): la fila puede cambiar o desaparecer al guardar
}) {
  const [estado, setEstado] = useState<Estado>({});
  const [pendiente, empezar] = useTransition();
  const [navegando, setNavegando] = useState(false); // tras guardar con destino el botón sigue bloqueado hasta que la página cambie
  const ir = useRouter();
  const [version, setVersion] = useState(0); // remontar los campos los vacía tras guardar
  // Next oculta la página en vez de desmontarla: al volver, el formulario ya enviado debe estar vacío y con el botón libre.
  // Solo tras un guardado que navega; un borrador sin enviar se conserva.
  const enviado = useRef(false);
  useLayoutEffect(() => () => {
    if (!enviado.current) return;
    enviado.current = false;
    setNavegando(false);
    setEstado({});
    setVersion((v) => v + 1);
  }, []);
  const idErr = useId();
  const formEl = useRef<HTMLFormElement>(null);
  const err = useRef<HTMLParagraphElement>(null);
  // El foco va al error ya pintado, o a la pregunta (así un segundo Enter no la contesta solo); con éxito no se mueve.
  const pregunta = useRef<HTMLDivElement>(null);
  // Solo el botón contesta «Sí»: si fuera de envío, un Enter en cualquier campo lo pulsaría (es el primero del formulario).
  const confirmado = useRef(false);
  useEffect(() => {
    if (estado.confirmar) pregunta.current?.focus();
    if (!estado.error) return;
    const campo = estado.campo && formEl.current?.querySelector<HTMLElement>(`[name="${estado.campo}"]:not([type=hidden]), [data-campo="${estado.campo}"]`);
    (campo || err.current)?.focus();
  }, [estado]);

  return (
    <CtxCampo value={{ campo: estado.campo, error: estado.error, base: idErr }}>
    <form
      ref={formEl} className={`frm${ancho ? " frm-ancho" : ""}`} aria-busy={pendiente} aria-describedby={estado.error ? idErr : undefined}
      // Cambiar un dato retira la pregunta: «Sí» nunca confirma un valor distinto del que se preguntó.
      onChange={() => { if (estado.confirmar) setEstado({}); }}
      onSubmit={(e) => {
        e.preventDefault();
        const datos = new FormData(e.currentTarget, (e.nativeEvent as SubmitEvent).submitter); // el botón pulsado viaja como dato
        if (confirmado.current) {
          datos.set("confirmar", "si");
          if (estado.valor) datos.set("confirmado", estado.valor); // a qué pregunta se contestó que sí
        }
        empezar(async () => {
          let r: Estado;
          try {
            r = await accion(datos);
          } catch (e) {
            unstable_rethrow(e); // redirect() de exigirRol (sesión vencida): Next debe navegar, no es un fallo de red
            r = { error: "No hay conexión con el servidor. Lo escrito se conserva; intenta de nuevo." };
          }
          // Un error de un campo que este formulario no muestra (p. ej. el reparto, que depende de la fecha) va al pie: nunca queda invisible.
          if (r.campo && !formEl.current?.querySelector(`[id="${idErrorCampo(idErr, r.campo)}"]`)) r = { ...r, campo: undefined };
          setEstado(r);
          if (r.ok) alGuardar?.();
          formEl.current?.dispatchEvent(new CustomEvent(ACCION_TERMINADA, { detail: r })); // los campos hijos pueden releer lo que dependía de la base
          if (r.ir) { enviado.current = true; setNavegando(true); ir.push(r.ir); return; }
          if (r.ok) setVersion((v) => v + 1);
          if (aviso && r.ok) window.dispatchEvent(new CustomEvent(AVISO_PAGINA, { detail: { texto: r.ok, aviso: !!(r.alerta || r.detalle?.length) } }));
        });
      }}
    >
      <div className="frm-campos" key={version}>{children}</div>
      {estado.confirmar && (
        <div ref={pregunta} tabIndex={-1} className="warn eg-dup" role="alert">
          <Icono nombre="triangle-alert" />
          <span>{estado.confirmar}</span>
          <button type="button" className="btn" disabled={pendiente}
            onClick={() => { confirmado.current = true; formEl.current?.requestSubmit(); confirmado.current = false; }}>{estado.si ?? "Sí, es correcta: guardar"}</button>
        </div>
      )}
      <div className="frm-pie">
        <button type="submit" className={`btn${peligro ? " btn-danger" : secundario ? "" : " btn-primary"}`} disabled={pendiente || navegando || deshabilitado}>
          {pendiente || navegando ? (<><Icono nombre="loader-circle" className="spin" />Guardando…</>) : boton}
        </button>
        {/* Dos regiones fijas: cambiar el role de un mismo nodo no se anuncia de forma fiable. */}
        {/* Hecho pero con pendientes (detalle): se muestra como aviso, no como éxito limpio. */}
        <p role="status" className={estado.ok && estado.detalle?.length ? "avisomsg" : "okmsg"}>{!aviso && estado.ok && !estado.error && <><Icono nombre={estado.detalle?.length ? "circle-alert" : "check"} /><span>{estado.ok}</span></>}</p>
        <p id={idErr} ref={err} tabIndex={-1} role="alert" className="err">{estado.error && !estado.campo && <><Icono nombre="circle-alert" /><span>{estado.error}</span></>}</p>
      </div>
      {!!estado.detalle?.length && <ul className="cfg-detalle">{estado.detalle.map((d, i) => <li key={i}>{d}</li>)}</ul>}
    </form>
    </CtxCampo>
  );
}
