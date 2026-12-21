"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { avisos, formatearFecha, formatearPlaca, placaDe, type Fila } from "@/lib/buscar";
import { buscarSocios } from "@/lib/acciones-busqueda";
import type { Rol } from "@/lib/menu";
import { Cobro } from "./cobro";

// inicial: viene de la lista de frecuencias pendientes (?v=vehículo&q=placa): se busca y se elige ese vehículo sin teclear.
export function Buscador({ rol, inicial }: { rol: Rol; inicial?: { vehiculo: string; texto: string } }) {
  const [filas, setFilas] = useState<Fila[]>([]);
  const [elegida, setElegida] = useState<Fila | null>(null);
  const caja = useRef<ControlBusqueda>(null);
  const [ocupado, setOcupado] = useState(false); // cobro en vuelo o por confirmar: no se puede cambiar de vehículo

  // F2 enfoca el buscador desde cualquier parte de la pantalla.
  useEffect(() => {
    const alTeclear = (e: KeyboardEvent) => {
      if (e.key === "F2") {
        e.preventDefault();
        if (!ocupado) caja.current?.enfocar();
      }
    };
    document.addEventListener("keydown", alTeclear);
    return () => document.removeEventListener("keydown", alTeclear);
  }, [ocupado]);

  // Estable: Cobro lo usa en un efecto y no debe reenganchar (ni robar el foco) en cada render.
  const nuevoCobro = useCallback(() => {
    caja.current?.limpiar();
    setElegida(null);
    caja.current?.enfocar();
  }, []);
  const elegir = (f: Fila) => caja.current?.elegir(f);

  // Con Activity la página sigue montada al volver por el mismo enlace: se empieza un cobro nuevo en vez de mostrar el anterior. Si hay un cobro en vuelo, no se toca.
  const ocupadoRef = useRef(ocupado);
  useEffect(() => { ocupadoRef.current = ocupado; });
  const vehiculoInicial = inicial?.vehiculo, textoInicial = inicial?.texto;
  useEffect(() => {
    if (!vehiculoInicial || !textoInicial || ocupadoRef.current) return;
    let vigente = true;
    nuevoCobro();
    void buscarSocios(textoInicial).then((r) => {
      const f = r.ok ? r.filas.find((x) => x.vehiculo_id === vehiculoInicial) : undefined;
      if (f && vigente && !ocupadoRef.current) caja.current?.elegir(f);
    }).catch(() => {}); // sin respuesta, la persona busca el vehículo a mano
    return () => { vigente = false; };
  }, [vehiculoInicial, textoInicial, nuevoCobro]);

  return (
    <>
      <CajaBusqueda ref={caja} etiqueta="Placa, nombre o documento del titular" placeholder="Ejemplo: 4821 KTR" autoFocus
        ocupado={ocupado} alElegir={setElegida} alEditar={() => setElegida(null)} alFilas={setFilas} />

      <div className="s-veh">
        <div className="sec-head">
          <h2 className="sec">Vehículo</h2>
          <div className="sec-lado">
            <Link href="/cobrar/frecuencias" className="enlace">Frecuencias pendientes</Link>
            <p className="hint hint-f2"><kbd>F2</kbd> busca otro</p>
          </div>
        </div>
        <div className="veh" aria-live="polite" aria-atomic="true">{elegida ? <Ficha f={elegida} filas={filas} alElegir={elegir} ocupado={ocupado} /> : <Vacia />}</div>
      </div>
      <Cobro key={elegida?.vehiculo_id ?? "ninguno"} rol={rol} elegida={elegida} alNuevo={nuevoCobro} alOcupado={setOcupado} />
    </>
  );
}

function Vacia() {
  return (
    <div className="veh-empty">
      <Icono nombre="search" />
      Escribe la placa, el nombre o el documento y elige de la lista con Enter.
    </div>
  );
}

function Ficha({ f, filas, alElegir, ocupado }: { f: Fila; filas: Fila[]; alElegir: (f: Fila) => void; ocupado: boolean }) {
  const { homonimos, otrosVehiculos } = avisos(f, filas);
  const anterior = f.placa_historica && f.placa_coincidente ? formatearPlaca(f.placa_coincidente) : null;
  return (
    <>
      {f.vehiculo_id ? (
        <div className="veh-main">
          <div className="plate">{placaDe(f)}</div>
          <div className="kv"><span className="k">Línea</span><span className="v">{f.linea ?? "—"}</span></div>
          <Titular f={f} />
        </div>
      ) : (
        <div className="veh-main" style={{ gridTemplateColumns: "minmax(0, 1fr)" }}>
          <Titular f={f} />
          <p>Esta persona no tiene ningún vehículo registrado.</p>
        </div>
      )}
      {(f.baja_fecha || anterior || homonimos.length > 0 || otrosVehiculos.length > 0) && (
        <div className="warns">
          {f.baja_fecha && <Aviso><b>Vehículo de baja desde el {formatearFecha(f.baja_fecha)}.</b> No se le puede cobrar: vehículo dado de baja.</Aviso>}
          {anterior && <Aviso><b>Buscaste una placa anterior ({anterior}).</b> El vehículo ahora tiene la placa {placaDe(f)}.</Aviso>}
          {homonimos.length > 0 && (
            <Aviso>
              <b>Hay otro socio con el mismo nombre en esta búsqueda.</b> Confirma con la persona: el otro es el código {homonimos[0].persona_codigo}
              {homonimos[0].documento_enmascarado ? `, documento ${homonimos[0].documento_enmascarado}` : ""}
              {homonimos[0].placa_actual ? ` (placa ${formatearPlaca(homonimos[0].placa_actual)})` : ""}.
            </Aviso>
          )}
          {otrosVehiculos.length > 0 && (
            <Aviso otros={otrosVehiculos.map((o) => (
              <button key={o.vehiculo_id} type="button" className="btn" disabled={ocupado} onClick={() => alElegir(o)}>{placaDe(o)}</button>
            ))}><b>Este titular tiene más vehículos en esta búsqueda: </b></Aviso>
          )}
        </div>
      )}
    </>
  );
}

function Titular({ f }: { f: Fila }) {
  return (
    <div className="titular">
      <div className="kv"><span className="k">Titular</span><span className="v">{f.nombre}</span></div>
      <div className="kv"><span className="k">{f.documento_enmascarado ? "Documento" : "Código"}</span><span className="v num">{f.documento_enmascarado ?? f.persona_codigo}</span></div>
    </div>
  );
}

function Aviso({ children, otros }: { children: React.ReactNode; otros?: React.ReactNode }) {
  return (
    <div className="warn">
      <Icono nombre="triangle-alert" />
      <span>{children}</span>
      {otros}
    </div>
  );
}
