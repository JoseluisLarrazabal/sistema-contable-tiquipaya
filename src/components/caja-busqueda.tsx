"use client";

import { useCallback, useEffect, useId, useImperativeHandle, useRef, useState, type Ref } from "react";
import { Icono } from "@/components/icono";
import { buscable, formatearPlaca, MAX_FILAS, placaDe, prepararFilas, type Fila } from "@/lib/buscar";
import { salir } from "@/lib/acciones-sesion";
import { buscarSocios } from "@/lib/acciones-busqueda";

type Estado = "reposo" | "corto" | "cargando" | "ok" | "red" | "servicio" | "sesion" | "permiso";

export type ControlBusqueda = { enfocar: () => void; limpiar: () => void; elegir: (f: Fila) => void };

const docDe = (f: Fila) => (f.documento_enmascarado ? `Doc. ${f.documento_enmascarado}` : `Cód. ${f.persona_codigo}`);

// Búsqueda por placa, nombre, documento o código (buscar_socios). La usan /cobrar y /socios: quien la monta decide qué hacer con la fila elegida.
export function CajaBusqueda({ etiqueta, placeholder, ocupado = false, autoFocus = false, unaPorPersona = false, errorId, alElegir, alEditar, alFilas, ref }: {
  etiqueta: string;
  placeholder: string;
  ocupado?: boolean;
  autoFocus?: boolean;
  unaPorPersona?: boolean; // quien busca personas y no vehículos: una fila por persona
  errorId?: string; // id del mensaje de error de quien la monta: se enlaza al campo y lo marca como inválido
  alElegir: (f: Fila) => void;
  alEditar?: () => void; // el texto cambió: lo elegido antes ya no corresponde
  alFilas?: (filas: Fila[]) => void;
  ref?: Ref<ControlBusqueda>;
}) {
  const uid = useId();
  const idQ = `${uid}q`, idRes = `${uid}r`, idOp = (i: number) => `${uid}o${i}`;
  const [texto, setTexto] = useState("");
  const [filas, setFilasEstado] = useState<Fila[]>([]);
  const [hayMas, setHayMas] = useState(false);
  const [estado, setEstado] = useState<Estado>("reposo");
  const [abierto, setAbierto] = useState(false);
  const [activo, setActivo] = useState(0);
  const [elegida, setElegida] = useState(false);
  const entrada = useRef<HTMLInputElement>(null);
  const espera = useRef<ReturnType<typeof setTimeout>>(undefined);
  const secuencia = useRef(0); // una respuesta vieja nunca pisa a la nueva

  const poner = useCallback((f: Fila[]) => { setFilasEstado(f); alFilas?.(f); }, [alFilas]);

  useEffect(() => () => clearTimeout(espera.current), []);
  useEffect(() => { document.getElementById(idOp(activo))?.scrollIntoView({ block: "nearest" }); }, [activo]); // eslint-disable-line react-hooks/exhaustive-deps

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
      setEstado(r.motivo);
      poner([]);
      setAbierto(false);
      return;
    }
    const { filas: todas, hayMas: mas } = prepararFilas(r.filas, unaPorPersona);
    setHayMas(mas);
    poner(todas);
    setActivo(0);
    setAbierto(todas.length > 0);
    setEstado("ok");
  }

  function programar(valor: string) {
    clearTimeout(espera.current);
    secuencia.current++; // invalida lo que esté en vuelo
    // El texto cambió: las filas de antes ya no corresponden. Enter no debe poder elegir una de ellas.
    poner([]);
    setAbierto(false);
    const t = valor.trim();
    if (!buscable(t)) {
      setEstado(t ? "corto" : "reposo");
      return;
    }
    setEstado("cargando");
    espera.current = setTimeout(() => consultar(t), 250);
  }

  function elegir(f: Fila) {
    if (ocupado) return;
    setElegida(true);
    setAbierto(false);
    setTexto(f.placa_actual && !unaPorPersona ? formatearPlaca(f.placa_actual) : f.nombre); // quien busca personas ve el nombre, no una de sus placas
    alElegir(f);
  }

  const limpiar = useCallback(() => {
    clearTimeout(espera.current);
    secuencia.current++;
    setTexto("");
    poner([]);
    setElegida(false);
    setAbierto(false);
    setEstado("reposo");
  }, [poner]);

  useImperativeHandle(ref, () => ({
    enfocar: () => { entrada.current?.focus(); entrada.current?.select(); },
    limpiar,
    elegir,
  }));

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
      else { limpiar(); alEditar?.(); }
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
    : estado === "permiso" ? "No tienes permiso para buscar."
    : "";

  return (
    <div className="s-search">
      <div className="field">
        <label htmlFor={idQ}>{etiqueta}</label>
        <div className="search-wrap">
          <Icono nombre="search" />
          <input
            ref={entrada} id={idQ} className="input input-plate" type="text" autoComplete="off" spellCheck={false} autoFocus={autoFocus}
            placeholder={placeholder} role="combobox" aria-expanded={lista} aria-controls={idRes} aria-autocomplete="list"
            aria-activedescendant={lista ? idOp(activo) : undefined} aria-describedby={`${uid}e ${uid}f${errorId ? ` ${errorId}` : ""}`} aria-invalid={falla || errorId ? true : undefined}
            value={texto} readOnly={ocupado}
            onChange={(e) => { if (ocupado) return; setTexto(e.target.value); setElegida(false); alEditar?.(); programar(e.target.value); }}
            onKeyDown={alTeclear}
            onFocus={() => filas.length && !elegida && setAbierto(true)}
            onBlur={() => setAbierto(false)}
          />
          <ul id={idRes} className="results" role="listbox" aria-label="Vehículos y socios encontrados" hidden={!lista}>
            {filas.map((f, i) => (
              <li key={`${f.persona_id}-${f.vehiculo_id}`} id={idOp(i)} role="option" aria-selected={i === activo}
                onMouseDown={(e) => e.preventDefault()} onClick={() => elegir(f)}>
                <span className="pl">{placaDe(f)}</span>
                <span className="ln">{f.linea && <><span className="sub">Categoría</span>{f.linea}</>}</span>
                <span>
                  {f.nombre}
                  {f.placa_historica && f.placa_coincidente && <span className="sub"> · placa anterior {formatearPlaca(f.placa_coincidente)}</span>}
                  {f.baja_fecha && <span className="sub"> · de baja</span>}
                  {!f.vehiculo_id && <span className="sub"> · sin vehículo</span>}
                  {f.nro_movil && <span className="sub"> · móvil {f.nro_movil}</span>}
                  {!unaPorPersona && f.es_doble != null && <> <span className={f.es_doble ? "etq etq-aviso" : "etq"}>{f.es_doble ? "Doble herramienta" : "Titular"}</span></>}
                  {f.bloqueado && <> <span className="etq etq-falta">Bloqueado</span></>}
                </span>
                <span className="ci">{docDe(f)}</span>
              </li>
            ))}
          </ul>
        </div>
      </div>
      {/* Dos regiones fijas: cambiar el role de un mismo nodo no se anuncia de forma fiable. */}
      <p id={`${uid}e`} className="hint" role="status" style={{ marginTop: 8, minHeight: 20 }}>{falla ? "" : mensaje}</p>
      <div id={`${uid}f`} className="err" role="alert">
        {falla && (
          <>
            <Icono nombre="circle-alert" />
            <span>{falla}</span>
            {estado === "sesion" && (
              <button type="button" className="enlace" onClick={() => salir()}>Salir y entrar de nuevo</button>
            )}
          </>
        )}
      </div>
    </div>
  );
}
