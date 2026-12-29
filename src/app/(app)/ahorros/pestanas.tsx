import Link from "next/link";
import type { Cobra, Rol } from "@/lib/menu";

type Seccion = "registrar" | "devolucion" | "consulta" | "habitual";

// Las secciones de Ahorros que ve cada rol. Ocultar no es seguridad: cada página vuelve a exigir el suyo.
export function Pestanas({ activa, rol, cobra }: { activa: Seccion; rol: Rol; cobra: Cobra }) {
  const secciones: [Seccion, string, string, boolean][] = [
    ["registrar", "/ahorros", "Registrar", cobra.ahorro],
    ["devolucion", "/ahorros/devolucion", "Devolución", rol !== "AUX"],
    ["consulta", "/ahorros/consulta", "Consulta", rol !== "VEN" && rol !== "FIS"],
    ["habitual", "/ahorros/habitual", "Ahorro habitual", true],
  ];
  return (
    <nav className="rep-tabs" aria-label="Secciones de ahorros">
      {secciones.filter((s) => s[3]).map(([k, ruta, texto]) => <Link key={k} href={ruta} aria-current={k === activa ? "page" : undefined}>{texto}</Link>)}
    </nav>
  );
}
