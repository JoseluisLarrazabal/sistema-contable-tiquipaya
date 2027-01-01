import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Icono } from "@/components/icono";

export const metadata = { title: "Errores del sistema" };

type Fila = { ruta: string; mensaje: string; veces: number; primera: string; ultima: string };
const cuando = new Intl.DateTimeFormat("es-BO", { timeZone: "America/La_Paz", dateStyle: "short", timeStyle: "short" });

export default function Page() {
  return <Suspense fallback={<p className="hint" role="status">Leyendo los errores…</p>}><Errores /></Suspense>;
}

async function Errores() {
  await exigirRol("ADM");
  const { data, error } = await (await crearCliente()).rpc("errores_sistema");
  if (error?.code === "42501") redirect("/sin-acceso");
  if (error?.code?.startsWith("PGRST30")) redirect("/entrar");
  if (error) console.error(`errores_sistema: ${error.code ?? ""} ${error.message}`);
  const filas = (data ?? []) as Fila[];
  return (
    <section className="view soc bit" aria-labelledby="err-titulo">
      <p className="migas"><Link href="/configuracion">← Configuración</Link></p>
      <h1 id="err-titulo" className="h1-soc">Errores del sistema</h1>
      <p className="hint">Fallos técnicos que el sistema no esperaba, los 100 más recientes. Uno repetido suma en la misma línea. Si la base de datos no responde no se pueden anotar aquí: quedan en el registro de Vercel.</p>
      {error && <p className="err" role="alert"><Icono nombre="circle-alert" />No se pudieron leer los errores. Intenta de nuevo.</p>}
      {!error && filas.length === 0 && <p className="hint" role="status">No hay errores anotados.</p>}
      {filas.length > 0 && (
        <ol className="bit-lista">
          {filas.map((f) => (
            <li key={`${f.ruta}|${f.mensaje}|${f.primera}`}>
              <p className="bit-cuando">
                <span className="num">{cuando.format(new Date(f.ultima))}</span>
                <span>{f.veces === 1 ? "1 vez" : `${f.veces} veces, desde el ${cuando.format(new Date(f.primera))}`}</span>
                {f.ruta && <span>{f.ruta}</span>}
              </p>
              <h2>{f.mensaje}</h2>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}
