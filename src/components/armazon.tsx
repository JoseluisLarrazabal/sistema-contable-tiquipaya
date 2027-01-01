"use client";

import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Icono } from "@/components/icono";
import { Barra } from "@/components/barra";
import { salir } from "@/lib/acciones-sesion";
import { rutaActiva, type ItemMenu } from "@/lib/menu";

const ENFOCABLES = "a[href], button:not([disabled])";

export function Armazon({ items, nombre, rol, children }: { items: ItemMenu[]; nombre: string; rol: string; children: React.ReactNode }) {
  const ruta = usePathname();
  const activa = rutaActiva(items, ruta);
  const [abierto, setAbierto] = useState(false);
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

  // Con poca altura el menú se desplaza: la opción actual queda siempre a la vista.
  useEffect(() => {
    if (matchMedia("(min-width: 761px)").matches) lateral.current?.querySelector('.nav [aria-current="page"]')?.scrollIntoView({ block: "nearest" });
  }, [activa]);

  return (
    <div className="shell">
      <a className="skip" href="#main">Saltar al contenido</a>
      <header className="topbar on-dark">
        <button ref={boton} type="button" className="menu-btn" aria-label={abierto ? "Cerrar menú" : "Abrir menú"} aria-expanded={abierto} aria-controls="lateral" onClick={() => setAbierto(!abierto)}>
          <Icono nombre="menu" />
        </button>
        <div className="brand"><Image className="brand-logo" src="/emblema-rueda.webp" alt="Emblema del sindicato" width={62} height={32} unoptimized loading="eager" /><span><span className="brand-sis">SISTEMA CONTABLE </span>SINDICATO MIXTO TIQUIPAYA</span></div>
        <Barra pantalla={children} alIr={() => setAbierto(false)} />
      </header>
      <div className={`scrim${abierto ? " open" : ""}`} onClick={() => { setAbierto(false); boton.current?.focus(); }} />
      <aside ref={lateral} id="lateral" className={`side${abierto ? " open" : ""}`}>
        <nav aria-label="Principal">
        <ul className="nav">
          {items.map((it, i) => (
            <li key={it.etiqueta}>
              {i > 0 && items[i - 1].grupo !== it.grupo && <div className="sep" role="separator" />}
              <Link href={it.ruta} aria-current={it.ruta === activa ? "page" : undefined} onClick={() => setAbierto(false)}>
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
