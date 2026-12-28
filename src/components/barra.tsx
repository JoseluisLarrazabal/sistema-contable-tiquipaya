"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { formatearFecha } from "@/lib/buscar";

type Datos = {
  tasa: { fecha: string; valor: number | null; falta: boolean } | null; // falta: no hay registrada ni se pudo registrar sola; valor es entonces la oficial del BCB, si respondió
  cajas: { id: string; nombre: string; moneda: string }[] | null; // null: su rol no cuenta cajas, o no se pudo leer
};

// El layout no se vuelve a pintar al navegar, así que la barra lee por su cuenta: al entrar, al cambiar de pantalla y cuando la pantalla
// se refresca (cambia `pantalla`, p. ej. al cerrar un arqueo). La pantalla nunca la espera.
export function Barra({ pantalla, registra, alIr }: { pantalla: React.ReactNode; registra: boolean; alIr: () => void }) {
  const ruta = usePathname();
  const [datos, setDatos] = useState<Datos | null>(null);
  const [abierta, setAbierta] = useState(false);
  const panel = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const corte = new AbortController(), { signal } = corte;
    const leer = () => fetch("/barra", { cache: "no-store", signal })
      .then((r) => (r.ok ? (r.json() as Promise<Datos>) : null))
      .catch(() => null)
      .then((d) => {
        if (!signal.aborted && d) setDatos(d); // un fallo suelto deja lo último leído
      });
    void leer();
    // Quien cobra puede quedarse todo el día en la misma pantalla: se relee al volver a la ventana y cada cinco minutos.
    window.addEventListener("focus", leer, { signal });
    const reloj = setInterval(leer, 300_000);
    return () => { corte.abort(); clearInterval(reloj); };
  }, [ruta, pantalla, abierta]);

  const { tasa, cajas } = datos ?? {};
  const faltan = cajas?.length ?? 0;
  const cifra = tasa?.valor != null && (
    <>
      <span className="sr">Tipo de cambio del {formatearFecha(tasa.fecha)}: </span>
      <span>USD</span> <span>Bs {tasa.valor.toLocaleString("es-BO", { minimumFractionDigits: 2, maximumFractionDigits: 6 })}</span>
    </>
  );
  return (
    <div className="barra">
      {tasa && (tasa.falta && registra ? (
        <Link href="/configuracion/cambio" className="barra-tasa falta" title="Registrar la tasa de hoy" onClick={alIr}>
          {cifra || "Sin tasa de hoy"}<span className="barra-registrar"> · Registrar</span>
        </Link>
      ) : <p className="barra-tasa" title={`Tipo de cambio del ${formatearFecha(tasa.fecha)}`}>{cifra || "Sin tasa de hoy"}{cifra && tasa.falta && <span className="barra-registrar"> · Sin registrar</span>}</p>)}
      {cajas && (
        <>
          <button type="button" className="campana" popoverTarget="avisos" aria-expanded={abierta} aria-label={faltan ? `Avisos: falta el arqueo de hoy en ${faltan} ${faltan === 1 ? "caja" : "cajas"}` : "Avisos: ningún arqueo pendiente"}>
            <Icono nombre="bell" />
            {faltan > 0 && <span className="campana-n" aria-hidden="true">{faltan}</span>}
          </button>
          {/* popover nativo: Escape o un clic afuera lo cierran y el foco vuelve al botón */}
          <div ref={panel} id="avisos" className="avisos" popover="auto" role="region" aria-label="Avisos" onToggle={(e) => setAbierta(e.newState === "open")}>
            {faltan === 0 ? <p>No falta ningún arqueo hoy.</p> : (
              <ul>
                {cajas.map((c) => (
                  <li key={c.id}>
                    <Link href={`/caja/arqueo?caja=${c.id}`} onClick={() => { panel.current?.hidePopover(); alIr(); }}>
                      <Icono nombre="triangle-alert" /><span>Falta el arqueo de hoy: {c.nombre}</span>
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </>
      )}
    </div>
  );
}
