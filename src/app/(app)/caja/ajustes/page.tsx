import { Suspense } from "react";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { registrarAjuste } from "./acciones";

export const metadata = { title: "Ajustes de caja" };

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
  const { data: cajas } = await supabase.from("v_cajas_catalogo").select("id, nombre, moneda").order("nombre");
  const { data: ajustes } = await supabase
    .from("v_ajustes_caja")
    .select("id, fecha, sentido, importe, motivo, caja_id, caja_nombre, moneda, deposito_operacion_id, created_at")
    .order("created_at", { ascending: false })
    .limit(50);

  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-caja">Ajustes de caja</h1>
      <p className="hint">Solo la contadora autoriza faltantes o sobrantes. Cada ajuste queda en bitácora. El depósito bancario se registra cuando se realiza.</p>

      <form action={async (fd: FormData) => {
        "use server";
        await registrarAjuste(
          String(fd.get("caja") ?? ""),
          String(fd.get("fecha") ?? ""),
          String(fd.get("sentido") ?? ""),
          String(fd.get("importe") ?? ""),
          String(fd.get("motivo") ?? ""),
        );
        redirect("/caja/ajustes");
      }} className="form">
        <label>Caja
          <select name="caja" required>
            {(cajas ?? []).map((c) => <option key={c.id} value={c.id}>{c.nombre} ({c.moneda})</option>)}
          </select>
        </label>
        <label>Fecha <input type="date" name="fecha" required /></label>
        <label>Sentido
          <select name="sentido" required>
            <option value="faltante">Faltante</option>
            <option value="sobrante">Sobrante</option>
          </select>
        </label>
        <label>Importe <input type="text" name="importe" required /></label>
        <label>Motivo <textarea name="motivo" required minLength={3} maxLength={300} /></label>
        <button type="submit" className="btn">Registrar ajuste</button>
      </form>

      <h2 className="sec">Últimos ajustes</h2>
      <table className="tbl">
        <thead>
          <tr><th>Fecha</th><th>Sentido</th><th className="num">Importe</th><th>Motivo</th><th>Depósito</th></tr>
        </thead>
        <tbody>
          {(ajustes ?? []).length === 0 && <tr><td colSpan={5} className="vacio">Sin ajustes registrados.</td></tr>}
          {(ajustes ?? []).map((a) => (
            <tr key={a.id}>
              <td>{a.fecha}</td>
              <td>{a.sentido}</td>
              <td className="num">{a.importe}</td>
              <td>{a.motivo}</td>
              <td>{a.deposito_operacion_id ? "Registrado" : "Pendiente"}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  );
}
