"use client";

import { useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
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
  const [version, setVersion] = useState(0); // remontar los campos los vacía tras guardar
  const aviso = useRef<HTMLParagraphElement>(null);

  return (
    <form
      className={`frm${ancho ? " frm-ancho" : ""}`} aria-busy={pendiente}
      onSubmit={(e) => {
        e.preventDefault();
        const datos = new FormData(e.currentTarget);
        empezar(async () => {
          const r = await accion(datos);
          setEstado(r);
          if (r.ok) setVersion((v) => v + 1);
          aviso.current?.focus();
        });
      }}
    >
      <div className="frm-campos" key={version}>{children}</div>
      <div className="frm-pie">
        <button type="submit" className="btn btn-primary" disabled={pendiente}>
          {pendiente ? (<><Icono nombre="loader-circle" className="spin" />Guardando…</>) : boton}
        </button>
        <p ref={aviso} tabIndex={-1} role={estado.error ? "alert" : "status"} className={estado.error ? "err" : "okmsg"}>
          {estado.error && <Icono nombre="circle-alert" />}
          {estado.error && <span>{estado.error}</span>}
          {estado.ok && <><Icono nombre="check" /><span>{estado.ok}</span></>}
        </p>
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
        etiqueta={etiqueta} placeholder="Nombre, documento o código"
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
