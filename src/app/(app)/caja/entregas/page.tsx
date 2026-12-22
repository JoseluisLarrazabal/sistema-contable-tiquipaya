import { Suspense } from "react";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { registrarEntrega } from "./acciones";

export const metadata = { title: "Entregas de efectivo" };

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
  const { data: entregas } = await supabase.from("v_entregas_efectivo").select("*").order("created_at", { ascending: false }).limit(50);

  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-caja">Entregas de efectivo con constancia</h1>
      <p className="hint">La auxiliar entrega el efectivo a la contadora con constancia firmada. La contadora hace el cierre general. Trazabilidad sin duplicar efectivo.</p>

      <form action={async (fd: FormData) => {
        "use server";
        await registrarEntrega(
          String(fd.get("responsable") ?? ""),
          String(fd.get("receptor") ?? ""),
          String(fd.get("fecha") ?? ""),
          String(fd.get("importe") ?? ""),
          String(fd.get("constancia") ?? ""),
        );
        redirect("/caja/entregas");
      }} className="form">
        <label>Responsable (UUID) <input type="text" name="responsable" required /></label>
        <label>Receptor (UUID) <input type="text" name="receptor" required /></label>
        <label>Fecha <input type="date" name="fecha" required /></label>
        <label>Importe <input type="text" name="importe" required /></label>
        <label>Constancia firmada <textarea name="constancia" required minLength={3} maxLength={300} /></label>
        <button type="submit" className="btn">Registrar entrega</button>
      </form>

      <h2 className="sec">Últimas entregas</h2>
      <table className="tbl">
        <thead>
          <tr><th>Fecha</th><th>Responsable</th><th>Receptor</th><th className="num">Importe</th><th>Constancia</th></tr>
        </thead>
        <tbody>
          {(entregas ?? []).length === 0 && <tr><td colSpan={5} className="vacio">Sin entregas registradas.</td></tr>}
          {(entregas ?? []).map((e) => (
            <tr key={e.id}>
              <td>{e.fecha}</td>
              <td>{e.responsable_id}</td>
              <td>{e.receptor_id}</td>
              <td className="num">{e.importe}</td>
              <td>{e.constancia}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  );
}
