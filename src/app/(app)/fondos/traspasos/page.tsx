import { Suspense } from "react";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { registrarTraspaso } from "./acciones";

export const metadata = { title: "Traspasos entre fondos" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  await exigirRol("CON", "ADM");
  const supabase = await crearCliente();
  // fondos reales son centros de costo; usamos v? no existe view de fondos. Usamos tabla app.centro_costo via view? none. Consultar v_cuentas? 
  // Usamos supabase.from("v_cajas_catalogo") solo para cajas; para fondos necesitamos centro_costo. No hay view. Consultar directamente.
  const { data: fondosReales } = await supabase.from("v_centros_costo").select("id, nombre, codigo").order("codigo");
  const { data: traspasos } = await supabase.from("v_traspasos_fondo").select("*").order("created_at", { ascending: false }).limit(50);

  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-caja">Traspasos entre fondos</h1>
      <p className="hint">Los traspasos entre fondos no generan ingresos adicionales. Solo la contadora los autoriza.</p>

      <form action={async (fd: FormData) => {
        "use server";
        await registrarTraspaso(
          String(fd.get("origen") ?? ""),
          String(fd.get("destino") ?? ""),
          String(fd.get("fecha") ?? ""),
          String(fd.get("importe") ?? ""),
          String(fd.get("motivo") ?? ""),
        );
        redirect("/fondos/traspasos");
      }} className="form">
        <label>Fondo de origen
          <select name="origen" required>
            {(fondosReales ?? []).map((f) => <option key={f.id} value={f.id}>{f.nombre} ({f.codigo})</option>)}
          </select>
        </label>
        <label>Fondo de destino
          <select name="destino" required>
            {(fondosReales ?? []).map((f) => <option key={f.id} value={f.id}>{f.nombre} ({f.codigo})</option>)}
          </select>
        </label>
        <label>Fecha <input type="date" name="fecha" required /></label>
        <label>Importe <input type="text" name="importe" required /></label>
        <label>Motivo <textarea name="motivo" required minLength={3} maxLength={300} /></label>
        <button type="submit" className="btn">Registrar traspaso</button>
      </form>

      <h2 className="sec">Últimos traspasos</h2>
      <table className="tbl">
        <thead>
          <tr><th>Fecha</th><th>Origen</th><th>Destino</th><th className="num">Importe</th><th>Motivo</th></tr>
        </thead>
        <tbody>
          {(traspasos ?? []).length === 0 && <tr><td colSpan={5} className="vacio">Sin traspasos registrados.</td></tr>}
          {(traspasos ?? []).map((t) => (
            <tr key={t.id}>
              <td>{t.fecha}</td>
              <td>{t.origen_nombre}</td>
              <td>{t.destino_nombre}</td>
              <td className="num">{t.importe}</td>
              <td>{t.motivo}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  );
}
