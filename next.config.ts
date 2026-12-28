import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  allowedDevOrigins: ["192.168.0.116", "localhost"],
  /* config options here */
  cacheComponents: true,
  partialPrefetching: true,
  async redirects() {
    return [
      { source: "/", destination: "/cobrar", permanent: false },
      // El plan de cuentas salió de Configuración: los enlaces y marcadores viejos siguen sirviendo.
      { source: "/configuracion/plan/:resto*", destination: "/plan/:resto*", permanent: false },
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
