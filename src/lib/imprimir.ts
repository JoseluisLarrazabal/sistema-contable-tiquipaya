// Qué se imprime lo decide quien llama, no lo que haya en el DOM: con cacheComponents Next conserva las páginas ya visitadas ocultas
// (Activity), así que un .rep-hoja o un .print-root de otra pantalla puede seguir ahí. globals.css solo mira este atributo.
export function imprimirComo(modo: "documento" | "reporte") {
  const h = document.documentElement;
  h.dataset.imprime = modo;
  window.addEventListener("afterprint", () => delete h.dataset.imprime, { once: true });
  // El emblema tiene que estar cargado antes de abrir el diálogo, o el papel sale sin él. Con 2 s de tope: sin imagen también se imprime.
  const faltan = [...document.querySelectorAll<HTMLImageElement>(".print-root img")].filter((i) => !i.complete);
  if (faltan.length === 0) return window.print();
  void Promise.race([Promise.all(faltan.map((i) => i.decode().catch(() => {}))), new Promise((ok) => setTimeout(ok, 2000))]).then(() => window.print());
}
