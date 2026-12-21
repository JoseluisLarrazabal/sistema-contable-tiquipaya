// Qué se imprime lo decide quien llama, no lo que haya en el DOM: con cacheComponents Next conserva las páginas ya visitadas ocultas
// (Activity), así que un .rep-hoja o un .print-root de otra pantalla puede seguir ahí. globals.css solo mira este atributo.
export function imprimirComo(modo: "documento" | "reporte") {
  const h = document.documentElement;
  h.dataset.imprime = modo;
  window.addEventListener("afterprint", () => delete h.dataset.imprime, { once: true });
  window.print();
}
