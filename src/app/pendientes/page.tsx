export const metadata = { title: "Pendientes", robots: { index: false } };

// Página pública (proxy.ts): la lista de la analista, con sus textos. No lee la base ni muestra datos de nadie.
const PENDIENTES = [
  ["SIS-136", "DEC-24 Hojas y frecuencias cobradas antes del 1 de enero: ¿ingreso o anticipo?", "22-dic-2026", "Backlog"],
  ["SIS-137", "DEC-25 Reparto de cada hoja de Bs 90 entre los cinco fondos", "22-dic-2026", "Backlog"],
  ["SIS-141", "DEC-27 Hojas 2026 por vehículo y forma de cobrar la nivelación", "22-dic-2026", "Backlog"],
  ["SIS-138", "DEC-26 Revisión del plan de cuentas V1.1 con la contadora", "23-dic-2026", "Backlog"],
  ["SIS-23", "COM-01 Formatos imprimibles de recibos y comprobantes", "Sin fecha", "Backlog con avance"],
  ["SIS-47", "CAP-01 Capacitación de ventanilla y arqueo", "Sin fecha", "Backlog con avance"],
  ["SIS-57", "IMP-01 UAT incremental por milestone", "Sin fecha", "Backlog con avance"],
  ["SIS-111", "IMP-02 Manual, capacitación presencial y acta de aceptación", "Sin fecha", "Backlog con avance"],
  ["SIS-56", "QA-03 Reproducir un día completo de operación con datos ficticios", "Sin fecha", "Backlog con avance"],
  ["SIS-159", "Pendiente de enviar a la contadora", "—", "Pendiente"],
  ["SIS-126", "Pendiente de enviar a la contadora", "—", "Pendiente"],
  ["SIS-125", "Pendiente de enviar a la contadora", "—", "Pendiente"],
  ["SIS-116", "Pendiente de enviar a la contadora", "—", "Pendiente"],
];

export default function Page() {
  return (
    <main className="view rep pendientes" id="main">
      <h1 className="rep-titulo">Tareas pendientes de la guía de entrega</h1>
      <p className="rep-periodo">Lista para presentar a la contadora. Datos ficticios. No incluye tareas ya terminadas (SIS-139, SIS-140, SIS-115, SIS-117, SIS-118, SIS-134).</p>
      <div className="rep-hoja" tabIndex={0} role="region" aria-label="Tareas pendientes">
        <table className="rep-tbl">
          <thead><tr><th scope="col">Issue</th><th scope="col">Tarea</th><th scope="col">Vence</th><th scope="col">Estado</th></tr></thead>
          <tbody>
            {PENDIENTES.map(([issue, tarea, vence, estado]) => (
              <tr key={issue}><td className="mono">{issue}</td><td>{tarea}</td><td>{vence}</td><td>{estado}</td></tr>
            ))}
          </tbody>
        </table>
      </div>
    </main>
  );
}
