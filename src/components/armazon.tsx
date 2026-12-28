"use client";

import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { salir } from "@/lib/acciones-sesion";
import type { ItemMenu } from "@/lib/menu";
import type { Tasa } from "@/app/(app)/ahorros/datos";

const ENFOCABLES = "a[href], button:not([disabled])";

export function Armazon({ items, nombre, rol, children, tasa }: { items: ItemMenu[]; nombre: string; rol: string; children: React.ReactNode; tasa?: Tasa | null }) {
  const ruta = usePathname();
  const [abierto, setAbierto] = useState(false);
  const [campana, setCampana] = useState(false);
  const boton = useRef<HTMLButtonElement>(null);
  const lateral = useRef<HTMLElement>(null);

  // Cajón en móvil abierto: foco adentro, Tab no escapa, Escape cierra y devuelve el foco al botón.
  useEffect(() => {
    if (!abierto) return;
    lateral.current?.querySelector<HTMLElement>(ENFOCABLES)?.focus();
    const ancho = matchMedia("(min-width: 761px)");
    const alCambiar = () => ancho.matches && setAbierto(false);
    const alTeclear = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setAbierto(false);
        boton.current?.focus();
      } else if (e.key === "Tab") {
        const lista = [boton.current!, ...(lateral.current?.querySelectorAll<HTMLElement>(ENFOCABLES) ?? [])];
        const primero = lista[0], ultimo = lista[lista.length - 1];
        if (e.shiftKey && document.activeElement === primero) { e.preventDefault(); ultimo.focus(); }
        else if (!e.shiftKey && document.activeElement === ultimo) { e.preventDefault(); primero.focus(); }
      }
    };
    ancho.addEventListener("change", alCambiar);
    document.addEventListener("keydown", alTeclear);
    return () => {
      ancho.removeEventListener("change", alCambiar);
      document.removeEventListener("keydown", alTeclear);
    };
  }, [abierto]);

  return (
    <div className="shell">
      <a className="skip" href="#main">Saltar al contenido</a>
      <header className="topbar on-dark">
        <button ref={boton} type="button" className="menu-btn" aria-label={abierto ? "Cerrar menú" : "Abrir menú"} aria-expanded={abierto} aria-controls="lateral" onClick={() => setAbierto(!abierto)}>
          <Icono nombre="menu" />
        </button>
        <div className="brand"><Image className="brand-logo" src="/emblema-rueda.webp" alt="Emblema del sindicato" width={62} height={32} unoptimized loading="eager" /><span>SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA</span></div>
        <div className="topbar-right" style={{ marginLeft: "auto", display: "flex", alignItems: "center", gap: 8 }}>
          {tasa?.valor != null && (
            <span className="hint" style={{ color: "#fff", fontSize: 12 }}>
              BCB {tasa.fecha}: {Number(tasa.valor).toFixed(2)} Bs/USD
            </span>
          )}
          <div style={{ position: "relative" }}>
            <button type="button" aria-label="Notificaciones" onClick={() => setCampana((v) => !v)} style={{ display: "flex", alignItems: "center", justifyContent: "center", width: 32, height: 32, background: "transparent", border: 0, color: "#fff", cursor: "pointer" }}>
              <Icono nombre="bell" />
            </button>
            {campana && (
              <div style={{ position: "absolute", right: 0, top: "100%", marginTop: 4, background: "#fff", color: "#000", border: "1px solid #ccc", borderRadius: 6, padding: 12, minWidth: 240, zIndex: 1000, boxShadow: "0 4px 12px rgba(0,0,0,.15)" }}>
                <p style={{ margin: 0, fontWeight: 600 }}>Notificaciones</p>
                {new Date().getHours() >= 17 && (
                  <p className="hint" style={{ margin: "8px 0 0" }}>Recordatorio: arquear la caja del día.</p>
                )}
                <p className="hint" style={{ margin: "8px 0 0" }}>Sin otras notificaciones por ahora.</p>
              </div>
            )}
          </div>
        </div>
      </header>
      <div className={`scrim${abierto ? " open" : ""}`} onClick={() => { setAbierto(false); boton.current?.focus(); }} />
      <aside ref={lateral} id="lateral" className={`side${abierto ? " open" : ""}`}>
        <nav aria-label="Principal">
        <ul className="nav">
          {items.map((it, i) => (
            <li key={it.etiqueta}>
              {i > 0 && items[i - 1].grupo !== it.grupo && <div className="sep" role="separator" />}
              <Link href={it.ruta} aria-current={ruta === it.ruta || ruta.startsWith(`${it.ruta}/`) ? "page" : undefined} onClick={() => setAbierto(false)}>
                <Icono nombre={it.icono} />{it.etiqueta}
              </Link>
            </li>
          ))}
        </ul>
        </nav>
        <div className="side-foot">
          <div className="who">{nombre}<small>{rol}</small><Link className="who-clave" href="/cambiar-clave" aria-current={ruta === "/cambiar-clave" ? "page" : undefined} onClick={() => setAbierto(false)}>Cambiar mi contraseña</Link></div>
          <form action={salir}>
            <button className="btn" type="submit" style={{ minHeight: 40, width: "100%" }}><Icono nombre="log-out" />Salir</button>
          </form>
        </div>
      </aside>
      <main className="main" id="main" tabIndex={-1} inert={abierto}>{children}</main>
    </div>
  );
}
