import type { Metadata } from "next";
import { IBM_Plex_Mono, Outfit } from "next/font/google";
import "./globals.css";

const outfit = Outfit({ variable: "--font-plex-sans", subsets: ["latin"], weight: ["400", "500", "600", "700"] });
const plexMono = IBM_Plex_Mono({ variable: "--font-plex-mono", subsets: ["latin"], weight: ["400", "500", "600"] });

export const metadata: Metadata = {
  title: { default: "SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA", template: "%s · SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA" },
  description: "Sistema del sindicato",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="es-BO" className={`${outfit.variable} ${plexMono.variable}`}>
      <head>
        <link rel="preload" as="image" href="/logo-sindicato.png" />
        <script
          dangerouslySetInnerHTML={{
            __html: `(function(){try{if(typeof crypto!=='undefined'&&!crypto.randomUUID){crypto.randomUUID=function(){var b;if(typeof crypto.getRandomValues==='function'){b=new Uint8Array(16);crypto.getRandomValues(b);b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;}else{b=[];for(var i=0;i<16;i++)b[i]=Math.floor(Math.random()*256);}var h=[];for(var i=0;i<16;i++)h.push(b[i].toString(16).padStart(2,'0'));return h.slice(0,4).join('')+'-'+h.slice(4,6).join('')+'-'+h.slice(6,8).join('')+'-'+h.slice(8,10).join('')+'-'+h.slice(10,16).join('');};}}catch(e){}})();`,
          }}
        />
      </head>
      <body>{children}</body>
    </html>
  );
}