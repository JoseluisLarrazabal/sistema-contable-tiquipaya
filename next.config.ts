import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  /* config options here */
  cacheComponents: true,
  partialPrefetching: true,
  async redirects() {
    return [
      { source: "/", destination: "/cobrar", permanent: false },
      // El plan de cuentas salió de Configuración: los enlaces y marcadores viejos siguen sirviendo.
      { source: "/configuracion/plan/:resto*", destination: "/plan/:resto*", permanent: false },
      // Fondos salió de Contabilidad.
      { source: "/contabilidad/fondos", destination: "/fondos", permanent: false },
      // El ahorro habitual se pone y se quita en Cobrar y en la ficha del vehículo.
      { source: "/ahorros/habitual", destination: "/ahorros", permanent: false },
      // La bitácora salió de Configuración.
      { source: "/configuracion/bitacora", destination: "/bitacora", permanent: false },
    ];
  },
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
