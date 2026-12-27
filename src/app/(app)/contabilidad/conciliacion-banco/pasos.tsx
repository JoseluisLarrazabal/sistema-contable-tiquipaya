import Link from "next/link";

// La conciliación bancaria son dos pantallas de un mismo trabajo: cargar lo que dice el banco y compararlo con los libros.
export function PasosBanco({ paso, caja }: { paso: 1 | 2; caja?: string | null }) {
  const q = caja ? `?caja=${caja}` : "";
  return (
    <nav aria-label="Pasos de la conciliación bancaria" className="rep-tabs">
      <Link href={`/contabilidad/extracto${q}`} aria-current={paso === 1 ? "page" : undefined}><small>Paso 1</small>Cargar el extracto</Link>
      <Link href={`/contabilidad/conciliacion-banco${q}`} aria-current={paso === 2 ? "page" : undefined}><small>Paso 2</small>Comparar y cerrar</Link>
    </nav>
  );
}
