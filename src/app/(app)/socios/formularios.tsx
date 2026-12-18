"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import { unstable_rethrow, useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { CajaBusqueda } from "@/components/caja-busqueda";
import type { Fila } from "@/lib/buscar";
import type { Estado } from "./acciones";

// Envía con onSubmit y no con action={}: así React no borra lo escrito cuando la base rechaza el dato.
export function FormAccion({ accion, boton, children, ancho }: {
  accion: (f: FormData) => Promise<Estado>;
  boton: string;
  children: React.ReactNode;
  ancho?: boolean;
}) {
  const [estado, setEstado] = useState<Estado>({});
  const [pendiente, empezar] = useTransition();
  const [navegando, setNavegando] = useState(false); // tras guardar con destino el botón sigue bloqueado hasta que la página cambie
  const ir = useRouter();
  const [version, setVersion] = useState(0); // remontar los campos los vacía tras guardar
  const idErr = useId();
  const err = useRef<HTMLParagraphElement>(null);
  // El foco va al error ya pintado; con éxito no se mueve.
  useEffect(() => { if (estado.error) err.current?.focus(); }, [estado]);

  return (
    <form
      className={`frm${ancho ? " frm-ancho" : ""}`} aria-busy={pendiente} aria-describedby={estado.error ? idErr : undefined}
      onSubmit={(e) => {
        e.preventDefault();
        const datos = new FormData(e.currentTarget);
        empezar(async () => {
          let r: Estado;
          try {
            r = await accion(datos);
          } catch (e) {
            unstable_rethrow(e); // redirect() de exigirRol (sesión vencida): Next debe navegar, no es un fallo de red
            r = { error: "No hay conexión con el servidor. Lo escrito se conserva; intenta de nuevo." };
          }
          setEstado(r);
          if (r.ir) { setNavegando(true); ir.push(r.ir); return; }
          if (r.ok) setVersion((v) => v + 1);
        });
      }}
    >
      <div className="frm-campos" key={version}>{children}</div>
      <div className="frm-pie">
        <button type="submit" className="btn btn-primary" disabled={pendiente || navegando}>
          {pendiente || navegando ? (<><Icono nombre="loader-circle" className="spin" />Guardando…</>) : boton}
        </button>
        {/* Dos regiones fijas: cambiar el role de un mismo nodo no se anuncia de forma fiable. */}
        <p role="status" className="okmsg">{estado.ok && !estado.error && <><Icono nombre="check" /><span>{estado.ok}</span></>}</p>
        <p id={idErr} ref={err} tabIndex={-1} role="alert" className="err">{estado.error && <><Icono nombre="circle-alert" /><span>{estado.error}</span></>}</p>
      </div>
    </form>
  );
}

export function ElegirPersona({ nombre, etiqueta, inicial }: { nombre: string; etiqueta: string; inicial?: { id: string; texto: string } }) {
  const [persona, setPersona] = useState<{ id: string; texto: string } | null>(inicial ?? null);
  return (
    <div className="picker">
      <input type="hidden" name={nombre} value={persona?.id ?? ""} />
      <CajaBusqueda
        etiqueta={etiqueta} placeholder="Nombre, documento o código" unaPorPersona
        alElegir={(f: Fila) => setPersona({ id: f.persona_id, texto: `${f.nombre} (${f.persona_codigo})` })}
        alEditar={() => setPersona(null)}
      />
      <p className="hint" role="status">{persona ? <>Elegido: <b>{persona.texto}</b></> : "Ninguna persona elegida."}</p>
    </div>
  );
}

// Búsqueda de /socios: lleva a la ficha del vehículo o, si la persona no tiene, a la de la persona.
export function BuscarSocio() {
  const ir = useRouter();
  return (
    <CajaBusqueda
      etiqueta="Placa, nombre, documento o código" placeholder="Ejemplo: 4821 KTR" autoFocus
      alElegir={(f) => ir.push(f.vehiculo_id ? `/socios/vehiculo/${f.vehiculo_id}` : `/socios/persona/${f.persona_id}`)}
    />
  );
}
