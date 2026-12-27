import type { Metadata } from "next";
import { IBM_Plex_Mono, Outfit } from "next/font/google";
import "./globals.css";

const outfit = Outfit({ variable: "--font-outfit", subsets: ["latin"], weight: ["400", "500", "600", "700"] });
const plexMono = IBM_Plex_Mono({ variable: "--font-plex-mono", subsets: ["latin"], weight: ["400", "500", "600"] });

export const metadata: Metadata = {
  title: { default: "SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA", template: "%s · SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA" },
  description: "Sistema del sindicato",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="es-BO" className={`${outfit.variable} ${plexMono.variable}`}>
      <body>{children}</body>
    </html>
  );
}
