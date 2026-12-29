"use client";

import Link from "next/link";
import { useEffect, useId, useState } from "react";
import { unstable_rethrow } from "next/navigation";
import { Icono } from "@/components/icono";
import { rutaLibro } from "@/lib/libros";
import { resta, type NodoPlan, type Personas } from "@/lib/plan-arbol";
import { personasDeCuenta } from "./acciones";
import { Saldo } from "./arbol-plan";

// Las personas de una cuenta se piden al abrirla y por páginas: con 770 socios no van en el árbol.
export function PersonasCuenta({ cuenta, hoy, inicial }: { cuenta: NodoPlan; hoy: string; inicial: string }) {
  const id = useId();
  const [escrito, setEscrito] = useState(inicial);
  const [pedido, setPedido] = useState({ buscar: inicial, pagina: 1 });
  const [r, setR] = useState<{ datos?: Personas; error?: string; de?: typeof pedido }>({});
  useEffect(() => {
    let vigente = true;
    // Abierta desde el buscador del árbol se vuelve a montar con cada tecla: la espera deja pedir solo la última.
    const espera = setTimeout(() => {
      personasDeCuenta(cuenta.id, pedido.buscar, pedido.pagina)
        .then((x) => { if (vigente) setR({ ...x, de: pedido }); })
        .catch((e) => { unstable_rethrow(e); if (vigente) setR({ error: "No hay conexión con el servidor. Intenta de nuevo.", de: pedido }); });
    }, inicial ? 300 : 0);
    return () => { vigente = false; clearTimeout(espera); };
  }, [cuenta.id, cuenta.saldo, pedido, inicial]);
  const cargando = r.de !== pedido;
  const d = r.datos;
  const paginas = d ? Math.max(1, Math.ceil(d.total / d.por_pagina)) : 1;
  // Con aria-disabled el botón no pierde el foco mientras carga; por eso el clic se descarta aquí.
  const ir = (pagina: number) => { if (!cargando && pagina >= 1 && pagina <= paginas) setPedido({ ...pedido, pagina }); };
  return (
    <div className="plan-personas" aria-busy={cargando}>
      <form className="lib-form" onSubmit={(e) => { e.preventDefault(); setPedido({ buscar: escrito, pagina: 1 }); }}>
        <div className="field lib-cuenta">
          <label htmlFor={id}>Buscar persona en {cuenta.nombre}</label>
          <input id={id} type="search" className="input" autoComplete="off" spellCheck={false} maxLength={80} value={escrito} placeholder="Nombre, número o código…" onChange={(e) => setEscrito(e.target.value)} />
        </div>
        <button type="submit" className="btn"><Icono nombre="search" />Buscar</button>
      </form>
      <p className="hint" role="status">
        {cargando ? "Cargando…" : d ? `${d.total} ${d.total === 1 ? "persona" : "personas"}${d.todos ? ": todos los socios y quien tenga movimiento" : " con movimiento"}.` : ""}
      </p>
      {r.error && !cargando && <p className="err" role="alert"><Icono nombre="circle-alert" />{r.error}</p>}
      {d && !r.error && (
        <>
          {d.filas.length > 0 && (
            <ul className="cfg-filas">
              {d.filas.map((p) => (
                <li key={p.id} className="cfg-fila">
                  <span className="cfg-txt">
                    <span>{p.nombre}</span>
                    <Link prefetch={false} className="hint num" href={rutaLibro("mayor", { cuenta: cuenta.id, persona: p.id, desde: `${hoy.slice(0, 4)}-01-01`, hasta: hoy })}
                      aria-label={`Libro Mayor de ${p.subcuenta}, ${p.nombre}`}>{p.subcuenta}</Link>
                  </span>
                  <span className="num"><Saldo n={p.saldo} resta={resta(cuenta)} /></span>
                </li>
              ))}
            </ul>
          )}
          {d.sin_persona !== 0 && !pedido.buscar && <p className="hint">Además, la cuenta tiene <b className="num"><Saldo n={d.sin_persona} resta={resta(cuenta)} /></b> sin persona.</p>}
          {paginas > 1 && (
            <nav aria-label="Páginas de personas" className="lib-paginas">
              <button type="button" className="btn" aria-disabled={cargando || pedido.pagina <= 1} onClick={() => ir(pedido.pagina - 1)}>Anterior</button>
              <span className="num">Página {pedido.pagina} de {paginas}</span>
              <button type="button" className="btn" aria-disabled={cargando || pedido.pagina >= paginas} onClick={() => ir(pedido.pagina + 1)}>Siguiente</button>
            </nav>
          )}
        </>
      )}
    </div>
  );
}
