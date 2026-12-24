export default function PendientesPage() {
  const pendientes = [
    { issue: "SIS-136", tarea: "DEC-24 Hojas y frecuencias cobradas antes del 1 de enero: ¿ingreso o anticipo?", vence: "22-dic-2026", estado: "Backlog" },
    { issue: "SIS-137", tarea: "DEC-25 Reparto de cada hoja de Bs 90 entre los cinco fondos", vence: "22-dic-2026", estado: "Backlog" },
    { issue: "SIS-141", tarea: "DEC-27 Hojas 2026 por vehículo y forma de cobrar la nivelación", vence: "22-dic-2026", estado: "Backlog" },
    { issue: "SIS-138", tarea: "DEC-26 Revisión del plan de cuentas V1.1 con la contadora", vence: "23-dic-2026", estado: "Backlog" },
    { issue: "SIS-23", tarea: "COM-01 Formatos imprimibles de recibos y comprobantes", vence: "Sin fecha", estado: "Backlog con avance" },
    { issue: "SIS-47", tarea: "CAP-01 Capacitación de ventanilla y arqueo", vence: "Sin fecha", estado: "Backlog con avance" },
    { issue: "SIS-57", tarea: "IMP-01 UAT incremental por milestone", vence: "Sin fecha", estado: "Backlog con avance" },
    { issue: "SIS-111", tarea: "IMP-02 Manual, capacitación presencial y acta de aceptación", vence: "Sin fecha", estado: "Backlog con avance" },
    { issue: "SIS-56", tarea: "QA-03 Reproducir un día completo de operación con datos ficticios", vence: "Sin fecha", estado: "Backlog con avance" },
    { issue: "SIS-159", tarea: "Pendiente de enviar a la contadora", vence: "—", estado: "Pendiente" },
    { issue: "SIS-126", tarea: "Pendiente de enviar a la contadora", vence: "—", estado: "Pendiente" },
    { issue: "SIS-125", tarea: "Pendiente de enviar a la contadora", vence: "—", estado: "Pendiente" },
    { issue: "SIS-116", tarea: "Pendiente de enviar a la contadora", vence: "—", estado: "Pendiente" },
  ];

  return (
    <main className="mx-auto max-w-5xl p-6">
      <h1 className="mb-4 text-2xl font-semibold">Tareas pendientes de la guía de entrega</h1>
      <p className="mb-6 text-sm text-gray-600">
        Lista para presentar a la contadora. Datos ficticios. No incluye tareas ya terminadas (SIS-139, SIS-140, SIS-115, SIS-117, SIS-118, SIS-134).
      </p>
      <table className="w-full border-collapse text-sm">
        <thead>
          <tr className="border-b text-left">
            <th className="py-2 pr-4">Issue</th>
            <th className="py-2 pr-4">Tarea</th>
            <th className="py-2 pr-4">Vence</th>
            <th className="py-2 pr-4">Estado</th>
          </tr>
        </thead>
        <tbody>
          {pendientes.map((p) => (
            <tr key={p.issue} className="border-b">
              <td className="py-2 pr-4 font-mono">{p.issue}</td>
              <td className="py-2 pr-4">{p.tarea}</td>
              <td className="py-2 pr-4">{p.vence}</td>
              <td className="py-2 pr-4">{p.estado}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </main>
  );
}