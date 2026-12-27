"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { avisos, formatearFecha, formatearPlaca, placaDe, prepararFilas, type Fila } from "@/lib/buscar";
import { buscarSocios } from "@/lib/acciones-busqueda";
import type { Rol } from "@/lib/menu";
import { ETIQUETA_MODALIDAD, UUID } from "@/lib/socios-entrada";
import { usePapel } from "../caja/contingencia/papel";
import { Cobro } from "./cobro";

// inicial: viene de la lista de frecuencias pendientes (?v=vehículo&q=placa): se busca y se elige ese vehículo sin teclear.
export function Buscador({ rol, conAhorro, inicial }: { rol: Rol; conAhorro: boolean; inicial?: { vehiculo: string; texto: string } }) {
  const [filas, setFilas] = useState<Fila[]>([]);
  const [elegida, setElegida] = useState<Fila | null>(null);
  const caja = useRef<ControlBusqueda>(null);
  const papel = usePapel(); // recibo del talonario de contingencia
  const [ocupado, setOcupado] = useState(false); // cobro en vuelo o por confirmar: no se puede cambiar de vehículo
  // Lo escribe Cobro al cambiar de fase y NO se limpia al ocultarse la pantalla (Activity): con un cobro por confirmar, la llegada desde otra pantalla no lo pisa.
  const ocupadoRef = useRef(false);
  const alOcupado = useCallback((o: boolean) => { ocupadoRef.current = o; setOcupado(o); }, []);
  const [llegada, setLlegada] = useState<string | null>(null); // por qué la llegada desde la lista no cambió el vehículo
  const manual = useRef(0); // cuenta lo que hace la cajera: toda búsqueda automática en curso queda cancelada
  const auto = useRef(false); // la elección en curso es la automática, no una de la cajera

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
  const nuevoDeLaCajera = useCallback(() => { manual.current++; setLlegada(null); nuevoCobro(); }, [nuevoCobro]);
  const elegir = (f: Fila) => caja.current?.elegir(f);
  const alElegirManual = (f: Fila) => { // la llegada automática (auto) no cuenta como acción de la cajera
    if (!auto.current) { manual.current++; setLlegada(null); }
    setElegida(f);
  };

  // Llegada desde la lista de frecuencias (?v=vehículo&q=placa): se busca y se elige ese vehículo sin teclear. La verdad es la URL de ahora
  // (se limpia al terminar), no lo que traía la página: así un Atrás no repite la llegada. Con Activity el efecto corre cada vez que se muestra.
  const vehiculoInicial = inicial?.vehiculo, textoInicial = inicial?.texto;
  useEffect(() => {
    const url = new URLSearchParams(window.location.search);
    const v = url.get("v"), q = (url.get("q") ?? "").trim().slice(0, 60);
    if (!v || !UUID.test(v) || q.length < 3) return;
    const limpiarUrl = () => window.history.replaceState(null, "", "/cobrar");
    if (ocupadoRef.current) {
      // Manda el cobro por confirmar: se ve por qué no cambió el vehículo.
      setLlegada("No se cambió de vehículo: hay un cobro sin confirmar. Termínalo o descártalo y busca el otro vehículo.");
      limpiarUrl();
      return;
    }
    let activo = true; // se apaga si el efecto se limpia: otra llegada o la pantalla se ocultó
    nuevoCobro();
    setLlegada(null);
    const inicio = manual.current;
    const vigente = () => activo && manual.current === inicio && !ocupadoRef.current;
    void buscarSocios(q).then((r) => {
      if (!vigente()) { if (activo) limpiarUrl(); return; } // la cajera ya eligió: sin limpiar, un Atrás repetiría la llegada
      const filas = r.ok ? prepararFilas(r.filas, false).filas : [];
      const f = filas.find((x) => x.vehiculo_id === v);
      if (!f) {
        setLlegada(r.ok ? "No se encontró ese vehículo en la búsqueda. Búscalo a mano con su placa o el nombre del titular." : "No se pudo buscar el vehículo. Búscalo a mano con su placa o el nombre del titular.");
      } else {
        setFilas(filas); // antes de elegir: los avisos de homónimos y de otros vehículos del titular salen de estas filas
        auto.current = true;
        try { caja.current?.elegir(f); } finally { auto.current = false; }
      }
      limpiarUrl();
    }).catch(() => {
      if (vigente()) setLlegada("No se pudo buscar el vehículo. Búscalo a mano con su placa o el nombre del titular.");
      if (activo) limpiarUrl();
    });
    return () => { activo = false; };
  }, [vehiculoInicial, textoInicial, nuevoCobro]);

  return (
    <>
      <CajaBusqueda ref={caja} etiqueta="Placa, nombre o documento del titular" placeholder="Ejemplo: 4821 KTR" autoFocus
        ocupado={ocupado} alElegir={alElegirManual} alEditar={() => { manual.current++; setLlegada(null); setElegida(null); }} alFilas={setFilas} />

      <div className="s-veh">
        <div className="sec-head">
          <h2 className="sec">Vehículo</h2>
          <div className="sec-lado">
            {papel ? null : ocupado // de la lista se sale a un cobro normal, con fecha de hoy
              ? <span className="enlace" aria-disabled="true" title="Termina o descarta el cobro pendiente antes de salir a la lista.">Frecuencias pendientes</span>
              : <Link href="/cobrar/frecuencias" className="enlace">Frecuencias pendientes</Link>}
            <p className="hint hint-f2"><kbd>F2</kbd> busca otro</p>
          </div>
        </div>
        <div className="veh" aria-live="polite" aria-atomic="true">
          {llegada && <p className="err" role="alert"><Icono nombre="circle-alert" />{llegada}</p>}
          {elegida ? <Ficha f={elegida} filas={filas} alElegir={elegir} ocupado={ocupado} deTalonario={!!papel} /> : <Vacia />}
        </div>
      </div>
      <Cobro key={elegida?.vehiculo_id ?? "ninguno"} rol={rol} conAhorro={conAhorro} elegida={elegida} alNuevo={nuevoDeLaCajera} alOcupado={alOcupado} />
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

function Ficha({ f, filas, alElegir, ocupado, deTalonario }: { f: Fila; filas: Fila[]; alElegir: (f: Fila) => void; ocupado: boolean; deTalonario: boolean }) {
  const { homonimos, otrosVehiculos } = avisos(f, filas);
  const anterior = f.placa_historica && f.placa_coincidente ? formatearPlaca(f.placa_coincidente) : null;
  return (
    <>
      {f.vehiculo_id ? (
        <div className="veh-main">
          <div className="plate">{placaDe(f)}</div>
          <div className="kv"><span className="k">Línea</span><span className="v">{f.linea ?? "—"}</span></div>
          <div className="kv"><span className="k">Modalidad</span><span className="v modalidad-cbs">
            {(["hoja_ruta", "radio_movil", "camioneta", "volqueta"] as const).map((m) => (
              <label key={m} className="cb-mod">
                <input type="checkbox" checked={f.modalidad === m} readOnly disabled />
                {m === "hoja_ruta" ? "LINEA" : m === "radio_movil" ? "RADIOMOVIL" : m.toUpperCase()}
              </label>
            ))}
          </span></div>
          <Titular f={f} />
          {f.modalidad && <Modalidad vehiculo={f.vehiculo_id} valor={f.modalidad} />}
        </div>
      ) : (
        <div className="veh-main" style={{ gridTemplateColumns: "minmax(0, 1fr)" }}>
          <Titular f={f} />
          <p>Esta persona no tiene ningún vehículo registrado.</p>
        </div>
      )}
      {(f.baja_fecha || anterior || homonimos.length > 0 || otrosVehiculos.length > 0) && (
        <div className="warns">
          {f.baja_fecha && <Aviso><b>Vehículo de baja desde el {formatearFecha(f.baja_fecha)}.</b> {deTalonario ? "Solo se registran recibos de esa fecha o anteriores." : "No se le puede cobrar: vehículo dado de baja."}</Aviso>}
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

// Solo muestra la modalidad del vehículo: se cambia en Socios y vehículos, no al cobrar.
function Modalidad({ vehiculo, valor }: { vehiculo: string; valor: string }) {
  return (
    <fieldset className="veh-mod" disabled>
      <legend>Modalidad</legend>
      <div className="eg-modo">
        {Object.entries(ETIQUETA_MODALIDAD).map(([m, etiqueta]) => (
          <label key={m}><input type="radio" name={`mod-${vehiculo}`} checked={valor === m} readOnly />{etiqueta}</label>
        ))}
      </div>
    </fieldset>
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
