import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { Icono } from "@/components/icono";
import { estado } from "./datos";

export const metadata = { title: "Configuración" };

// Pantallas ya construidas; el resto de la lista se completa en las entregas siguientes (CFG-01b y CFG-01c).
const CON_PANTALLA = new Set(["/configuracion/gestion", "/configuracion/series", "/configuracion/cajas", "/configuracion/fondos", "/configuracion/lineas"]);

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Lista />
    </Suspense>
  );
}

async function Lista() {
  await exigirRol("CON", "ADM");
  const items = await estado();
  const hechos = items.filter((i) => i.ok).length;
  const completo = hechos === items.length;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Configuración</h1>
      <p role="status" className="cfg-resumen">
        <b>{hechos} de {items.length}</b> listos. {completo ? "El sistema está listo para cobrar." : "Completa lo que falta, de arriba abajo."}
      </p>
      {completo && <p><Link href="/cobrar" className="btn btn-primary">Ir a Cobrar</Link></p>}
      <ol className="cfg-lista">
        {items.map((i) => (
          <li key={i.clave} className="cfg-item">
            <span className={`etq ${i.ok ? (i.aviso ? "etq-aviso" : "etq-ok") : "etq-falta"}`}>
              <Icono nombre={i.ok && !i.aviso ? "check" : "circle-alert"} />{i.ok ? (i.aviso ? "Con aviso" : "Hecho") : "Falta"}
            </span>
            <div className="cfg-txt">
              <b>{i.titulo}</b>
              <span className="hint">{i.detalle}</span>
            </div>
            {CON_PANTALLA.has(i.ruta)
              ? (i.ok ? <Link href={i.ruta} className="cfg-rev">Revisar</Link> : <Link href={i.ruta} className="btn btn-primary">Configurar</Link>)
              : <span className="hint">Próxima entrega</span>}
          </li>
        ))}
      </ol>
    </section>
  );
}
