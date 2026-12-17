"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { avisos, formatearFecha, formatearPlaca, MAX_FILAS, type Fila } from "@/lib/buscar";
import { salir } from "@/lib/acciones-sesion";
import { buscarSocios } from "./acciones";
import { Cobro } from "./cobro";

type Estado = "reposo" | "corto" | "cargando" | "ok" | "red" | "servicio" | "sesion";

const placaDe = (f: Fila) => (f.placa_actual ? formatearPlaca(f.placa_actual) : "Sin placa");
const docDe = (f: Fila) => (f.documento_enmascarado ? `Doc. ${f.documento_enmascarado}` : `Cód. ${f.persona_codigo}`);

export function Buscador() {
  const [texto, setTexto] = useState("");
  const [filas, setFilas] = useState<Fila[]>([]);
  const [hayMas, setHayMas] = useState(false);
  const [estado, setEstado] = useState<Estado>("reposo");
  const [abierto, setAbierto] = useState(false);
  const [activo, setActivo] = useState(0);
  const [elegida, setElegida] = useState<Fila | null>(null);
  const entrada = useRef<HTMLInputElement>(null);
  const espera = useRef<ReturnType<typeof setTimeout>>(undefined);
  const secuencia = useRef(0); // una respuesta vieja nunca pisa a la nueva
  const [ocupado, setOcupado] = useState(false); // cobro en vuelo o por confirmar: no se puede cambiar de vehículo

  // F2 enfoca el buscador desde cualquier parte de la pantalla.
  useEffect(() => {
    const alTeclear = (e: KeyboardEvent) => {
      if (e.key === "F2") {
        e.preventDefault();
        if (ocupado) return;
        entrada.current?.focus();
        entrada.current?.select();
      }
    };
    document.addEventListener("keydown", alTeclear);
    return () => document.removeEventListener("keydown", alTeclear);
  }, [ocupado]);

  useEffect(() => () => clearTimeout(espera.current), []);

  useEffect(() => {
    document.getElementById(`opcion-${activo}`)?.scrollIntoView({ block: "nearest" });
  }, [activo]);

  async function consultar(t: string) {
    const mia = ++secuencia.current;
    setEstado("cargando");
    let r;
    try {
      r = await buscarSocios(t);
    } catch {
      if (mia === secuencia.current) setEstado("red");
      return;
    }
    if (mia !== secuencia.current) return;
    if (!r.ok) {
      setEstado(r.motivo === "corto" ? "corto" : r.motivo);
      setFilas([]);
      setAbierto(false);
      return;
    }
    setHayMas(r.filas.length > MAX_FILAS);
    setFilas(r.filas.slice(0, MAX_FILAS));
    setActivo(0);
    setAbierto(r.filas.length > 0);
    setEstado("ok");
  }

  function programar(valor: string) {
    clearTimeout(espera.current);
    secuencia.current++; // invalida lo que esté en vuelo
    // El texto cambió: las filas de antes ya no corresponden. Enter no debe poder elegir una de ellas.
    setFilas([]);
    setAbierto(false);
    const t = valor.trim();
    if (t.length < 3) {
      setEstado(t ? "corto" : "reposo");
      return;
    }
    setEstado("cargando");
    espera.current = setTimeout(() => consultar(t), 250);
  }

  function elegir(f: Fila) {
    if (ocupado) return;
    setElegida(f);
    setAbierto(false);
    setTexto(f.placa_actual ? formatearPlaca(f.placa_actual) : f.nombre);
  }

  const limpiar = useCallback(() => {
    clearTimeout(espera.current);
    secuencia.current++;
    setTexto("");
    setFilas([]);
    setElegida(null);
    setAbierto(false);
    setEstado("reposo");
  }, []);

  // Estable: Cobro lo usa en un efecto y no debe reenganchar (ni robar el foco) en cada render.
  const nuevoCobro = useCallback(() => {
    limpiar();
    entrada.current?.focus();
  }, [limpiar]);

  function alTeclear(e: React.KeyboardEvent) {
    if (ocupado) return;
    if ((e.key === "ArrowDown" || e.key === "ArrowUp") && filas.length) {
      e.preventDefault();
      if (!abierto) return setAbierto(true);
      setActivo((a) => (a + (e.key === "ArrowDown" ? 1 : -1) + filas.length) % filas.length);
    } else if (e.key === "Enter") {
      e.preventDefault();
      if (estado === "cargando") return;
      if (abierto && filas[activo]) elegir(filas[activo]);
      else if (estado === "red" || estado === "servicio") consultar(texto.trim());
    } else if (e.key === "Escape") {
      e.preventDefault();
      if (abierto) setAbierto(false);
      else limpiar();
    }
  }

  const lista = abierto && filas.length > 0;
  const mensaje =
    estado === "cargando" ? "Buscando…"
    : estado === "corto" ? "Escribe al menos 3 caracteres."
    : estado === "ok" && filas.length === 0 ? `No hay ningún socio ni vehículo con "${texto.trim()}". Revisa la placa o busca por nombre o documento.`
    : estado === "ok" && hayMas ? `Hay más de ${MAX_FILAS} resultados. Escribe más para afinar.`
    : estado === "ok" && lista ? `${filas.length} ${filas.length === 1 ? "resultado" : "resultados"}. Usa las flechas y Enter.`
    : "";
  const falla =
    estado === "red" ? "No hay conexión con el servidor. Revisa la red y presiona Enter para reintentar."
    : estado === "servicio" ? "El servicio no respondió. Presiona Enter para reintentar."
    : estado === "sesion" ? "Tu sesión terminó o tu cuenta ya no tiene acceso."
    : "";

  return (
    <>
      <div className="s-search">
        <div className="field">
          <label htmlFor="q">Placa, nombre o documento del titular</label>
          <div className="search-wrap">
            <Icono nombre="search" />
            <input
              ref={entrada} id="q" className="input input-plate" type="text" autoComplete="off" spellCheck={false} autoFocus
              placeholder="Ejemplo: 4821 KTR" role="combobox" aria-expanded={lista} aria-controls="resultados" aria-autocomplete="list"
              aria-activedescendant={lista ? `opcion-${activo}` : undefined} aria-describedby="q-estado q-falla" aria-invalid={falla ? true : undefined}
              value={texto} readOnly={ocupado}
              onChange={(e) => { if (ocupado) return; setTexto(e.target.value); setElegida(null); programar(e.target.value); }}
              onKeyDown={alTeclear}
              onFocus={() => filas.length && !elegida && setAbierto(true)}
              onBlur={() => setAbierto(false)}
            />
            <ul id="resultados" className="results" role="listbox" aria-label="Vehículos y socios encontrados" hidden={!lista}>
              {filas.map((f, i) => (
                <li key={`${f.persona_id}-${f.vehiculo_id}`} id={`opcion-${i}`} role="option" aria-selected={i === activo}
                  onMouseDown={(e) => e.preventDefault()} onClick={() => elegir(f)}>
                  <span className="pl">{placaDe(f)}</span>
                  <span className="ln">{f.linea ? `Línea ${f.linea}` : ""}</span>
                  <span>
                    {f.nombre}
                    {f.placa_historica && f.placa_coincidente && <span className="sub"> · placa anterior {formatearPlaca(f.placa_coincidente)}</span>}
                    {f.baja_fecha && <span className="sub"> · de baja</span>}
                    {!f.vehiculo_id && <span className="sub"> · sin vehículo</span>}
                  </span>
                  <span className="ci">{docDe(f)}</span>
                </li>
              ))}
            </ul>
          </div>
        </div>
        {/* Dos regiones fijas: cambiar el role de un mismo nodo no se anuncia de forma fiable. */}
        <p id="q-estado" className="hint" role="status" style={{ marginTop: 8, minHeight: 20 }}>{falla ? "" : mensaje}</p>
        <div id="q-falla" className="err" role="alert">
          {falla && (
            <>
              <Icono nombre="circle-alert" />
              <span>{falla}</span>
              {estado === "sesion" && (
                <form action={salir}><button type="submit" className="enlace">Salir y entrar de nuevo</button></form>
              )}
            </>
          )}
        </div>
      </div>

      <div className="s-veh">
        <div className="sec-head">
          <h2 className="sec">Vehículo</h2>
          <p className="hint hint-f2"><kbd>F2</kbd> busca otro</p>
        </div>
        <div className="veh" aria-live="polite" aria-atomic="true">{elegida ? <Ficha f={elegida} filas={filas} alElegir={elegir} ocupado={ocupado} /> : <Vacia />}</div>
      </div>
      <Cobro key={elegida?.vehiculo_id ?? "ninguno"} elegida={elegida} alNuevo={nuevoCobro} alOcupado={setOcupado} />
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
