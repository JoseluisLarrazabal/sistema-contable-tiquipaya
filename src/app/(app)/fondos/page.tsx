import { Suspense } from "react";
import Link from "next/link";
import { hoyIso } from "@/lib/fechas";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerOpciones } from "../contabilidad/asientos/datos";
import { CuentaTraspaso, ListaTraspasos, NuevoTraspaso, type TraspasoFondo } from "../contabilidad/fondos/traspasos";

export const metadata = { title: "Fondos" };
const TOPE = 100;

export default function Page() {
  return <Suspense fallback={null}><Pantalla /></Suspense>;
}

async function Pantalla() {
  const ctx = await exigirRol(...LECTURA);
  const actua = escribe(ctx.rol);
  const supabase = await crearCliente();
  const [lista, ajustes, opciones] = await Promise.all([
    supabase.from("v_traspasos_fondo").select("*").order("fecha", { ascending: false }).order("numero", { ascending: false }).limit(TOPE),
    supabase.from("v_ajustes").select("traspaso_fondo_debe").maybeSingle(),
    actua ? leerOpciones(supabase) : null,
  ]);
  const falla = lista.error ?? ajustes.error;
  if (falla) throw new Error(`traspasos-fondos: ${falla.message}`);
  const filas = lista.data as TraspasoFondo[];
  const actual = ajustes.data?.traspaso_fondo_debe ?? null; // la misma en el Haber
  const cuentas = (opciones?.cuentas ?? []).filter((c) => (c.clase === "ingreso" || c.clase === "gasto") && c.moneda === "BOB" && !c.persona).map(({ codigo, nombre }) => ({ codigo, nombre }));
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Fondos</h1>
      <p className="hint">Traspasos entre fondos y reportes de distribución.</p>
      <div className="caja">
        <h2>Traspasos entre fondos</h2>
        <p className="hint">El dinero no se mueve de su caja ni de su banco: solo cambia a qué fondo pertenece.</p>
        {opciones && (cuentas.some((k) => k.codigo === actual)
          ? <div className="caja"><h2>Nuevo traspaso</h2><NuevoTraspaso fondos={opciones.fondos} hoy={hoyIso()} /></div>
          : <p className="warn">Antes de registrar un traspaso, elige abajo la cuenta de su asiento.</p>)}
        <ListaTraspasos filas={filas} org={ctx.orgNombre} actua={actua} />
        {filas.length === TOPE && <p className="hint">Se ven los {TOPE} más recientes. Los demás están en el Libro Diario.</p>}
        {opciones && <div className="caja"><h2>Cuenta del asiento</h2><CuentaTraspaso cuentas={cuentas} actual={actual} /></div>}
      </div>
      <div className="caja">
        <h2>Distribución de hojas de ruta</h2>
        <p className="hint">Reporte pendiente de conexión con los datos de hojas vendidas por fondo.</p>
      </div>
    </section>
  );
}
