// Qué se imprime lo decide quien llama, no lo que haya en el DOM: con cacheComponents Next conserva las páginas ya visitadas ocultas
// (Activity), así que un .rep-hoja o un .print-root de otra pantalla puede seguir ahí. globals.css solo mira este atributo.
// Devuelve la promesa: quien imprime la espera antes de habilitar su botón (un segundo clic imprimiría otra vez, ya como COPIA).
export async function imprimirComo(modo: "documento" | "reporte") {
  const h = document.documentElement;
  h.dataset.imprime = modo;
  window.addEventListener("afterprint", () => delete h.dataset.imprime, { once: true });
  // El emblema tiene que estar cargado antes de abrir el diálogo, o el papel sale sin él. Con 2 s de tope: sin imagen también se imprime.
  const faltan = modo === "documento" ? [...document.querySelectorAll<HTMLImageElement>(".print-root img")].filter((i) => !i.complete) : [];
  if (faltan.length > 0) await Promise.race([Promise.all(faltan.map((i) => i.decode().catch(() => {}))), new Promise((ok) => setTimeout(ok, 2000))]);
  if (modo === "documento") medirRollos();
  window.print();
}

// Alto por ancho de cada recibo de rollo: con eso globals.css lo reduce si no entra en la hoja elegida en el diálogo.
function medirRollos() {
  for (const tk of document.querySelectorAll<HTMLElement>(".print-root .tk")) {
    const raiz = tk.parentElement!;
    raiz.classList.add("mide");
    // 3 % de holgura: las letras al imprimir pueden ocupar algo más que en pantalla. Oculto (otra pantalla), mide cero y no se toca.
    if (tk.offsetWidth) tk.style.setProperty("--tk-alto", ((tk.offsetHeight / tk.offsetWidth) * 1.03).toFixed(3));
    raiz.classList.remove("mide");
  }
}
