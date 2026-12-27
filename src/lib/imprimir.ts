// Qué se imprime lo decide quien llama, no lo que haya en el DOM: con cacheComponents Next conserva las páginas ya visitadas ocultas
// (Activity), así que un .rep-hoja o un .print-root de otra pantalla puede seguir ahí. globals.css solo mira este atributo.
export function imprimirComo(modo: "documento" | "reporte") {
  const h = document.documentElement;
  h.dataset.imprime = modo;
  const raiz = document.querySelector(".print-root");
  const imgs = raiz ? Array.from(raiz.querySelectorAll("img")) : [];
  const pendientes = imgs.filter((img) => !img.complete);
  const imprimir = () => {
    window.addEventListener("afterprint", () => delete h.dataset.imprime, { once: true });
    window.print();
  };
  if (pendientes.length === 0) {
    imprimir();
    return;
  }
  let restantes = pendientes.length;
  let listo = false;
  const terminar = () => {
    if (listo) return;
    listo = true;
    imprimir();
  };
  const uno = () => {
    restantes -= 1;
    if (restantes <= 0) terminar();
  };
  pendientes.forEach((img) => {
    img.addEventListener("load", uno, { once: true });
    img.addEventListener("error", uno, { once: true });
  });
  // Evita bloquear la impresión si una imagen no termina de cargar.
  window.setTimeout(terminar, 2000);
}
