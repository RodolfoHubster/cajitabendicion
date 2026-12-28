import AvisoDemo from './componentes/AvisoDemo'
import AvisoIdioma from './componentes/AvisoIdioma'
import AvisoPruebas from './componentes/AvisoPruebas'
import Video from './paginas/publico/Video'
import Encabezado from './componentes/Encabezado'
import Pie from './componentes/Pie'
import RedDeSeguridad from './componentes/RedDeSeguridad'
import { useEffect } from 'react'
import { useLocation } from 'react-router-dom'
import { etiquetaParaPagina } from './datos/anuncios'
import { enDemo } from './datos/demo'
import { ponerManifiesto } from './datos/instalar'
import AppRouter from './rutas/AppRouter'
import IrArriba from './rutas/IrArriba'
import { useAnchoPagina } from './rutas/anchoPagina'

export default function App() {
  // Lo publico va angosto; el panel, ancho (ver rutas/anchoPagina.js).
  const ancho = useAnchoPagina()
  const { pathname } = useLocation()
  // En el panel se anima solo la pagina, no el menu (DisenoAdmin.jsx).
  const enPanel = (pathname.startsWith('/admin') && pathname !== '/admin/login') || pathname === '/escanear'

  //  En el panel se instala la app del equipo; en lo demas, la de la gente.
  useEffect(() => ponerManifiesto(pathname), [pathname])

  //  Google Ads, solo en Inicio, Calendario, Fila en vivo y Preguntas
  //  (src/datos/anuncios.js). En cualquier otra pagina se apaga.
  useEffect(() => {
    etiquetaParaPagina(pathname, { demo: enDemo() })
  }, [pathname])

  //  El video para la pagina de la iglesia: a pantalla completa, sin el
  //  encabezado ni el pie (se ve encima de otra pagina).
  if (pathname === '/video') return <Video />

  return (
    <div className="min-h-screen bg-fondo text-principal">
      {/* Antes del encabezado: no dibuja nada, solo sube el scroll al
          cambiar de pantalla. */}
      <IrArriba />

      {/* Solo con la base de pruebas: que nunca se confundan. */}
      <AvisoPruebas />
      {/* Solo con ?demo=1, para grabar el video: nada se guarda. */}
      <AvisoDemo />
      <Encabezado />
      {/* Fuera del encabezado fijo: se va con el scroll en vez de robarle
          altura a la pantalla todo el tiempo. */}
      <AvisoIdioma />
      <main className={`mx-auto w-full ${ancho} p-4`}>
        {/* Si una pantalla falla, un aviso con que hacer, no una pagina en
            blanco. Con key: al cambiar de pagina se reinicia. */}
        <RedDeSeguridad key={pathname}>
          <div className={enPanel ? undefined : 'entrar-pagina'}>
            <AppRouter />
          </div>
        </RedDeSeguridad>
      </main>
      <Pie />
    </div>
  )
}
