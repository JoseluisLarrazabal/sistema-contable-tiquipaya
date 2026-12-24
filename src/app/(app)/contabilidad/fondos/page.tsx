import { Suspense } from "react";
import Link from "next/link";
import { hoyIso } from "@/lib/fechas";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerOpciones } from "../asientos/datos";
import { CuentasTraspaso, ListaTraspasos, NuevoTraspaso, type TraspasoFondo } from "./traspasos";

export const metadata = { title: "Traspasos entre fondos" };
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
    supabase.from("v_ajustes").select("traspaso_fondo_debe, traspaso_fondo_haber").maybeSingle(),
    actua ? leerOpciones(supabase) : null,
  ]);
  const falla = lista.error ?? ajustes.error;
  if (falla) throw new Error(`traspasos-fondos: ${falla.message}`);
  const filas = lista.data as TraspasoFondo[];
  const debe = ajustes.data?.traspaso_fondo_debe ?? null, haber = ajustes.data?.traspaso_fondo_haber ?? null;
  const cuentas = (opciones?.cuentas ?? []).filter((c) => (c.clase === "ingreso" || c.clase === "gasto") && c.moneda === "BOB" && !c.persona).map(({ codigo, nombre }) => ({ codigo, nombre }));
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/contabilidad">← Contabilidad</Link></p>
      <h1 id="titulo" className="h1-soc">Traspasos entre fondos</h1>
      <p className="hint">El dinero no se mueve de su caja ni de su banco: solo cambia a qué fondo pertenece.</p>
      {opciones && ([debe, haber].every((c) => cuentas.some((k) => k.codigo === c))
        ? <div className="caja"><h2>Nuevo traspaso</h2><NuevoTraspaso fondos={opciones.fondos} hoy={hoyIso()} /></div>
        : <p className="warn">Antes de registrar un traspaso, elige abajo las cuentas de su asiento.</p>)}
      <ListaTraspasos filas={filas} org={ctx.orgNombre} actua={actua} />
      {filas.length === TOPE && <p className="hint">Se ven los {TOPE} más recientes. Los demás están en el Libro Diario.</p>}
      {opciones && <div className="caja"><h2>Cuentas del asiento</h2><CuentasTraspaso cuentas={cuentas} debe={debe} haber={haber} /></div>}
    </section>
  );
}
