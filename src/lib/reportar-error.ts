// Avisa al servidor de un fallo del navegador. Cada mensaje una vez y pocos por página: un error en bucle no inunda el registro.
const vistos = new Set<string>();
export function reportarError(mensaje: string) {
  if (!mensaje || vistos.has(mensaje) || vistos.size >= 5) return;
  vistos.add(mensaje);
  // keepalive: sale aunque la persona cierre la página. Sin red no hay a quién avisar.
  fetch("/errores-navegador", { method: "POST", keepalive: true, headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ruta: location.pathname, mensaje: mensaje.slice(0, 500) }) }).catch(() => {});
}
