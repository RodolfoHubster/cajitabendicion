/**
 * La etiqueta de Google Ads (Google Ad Grants, pedido del pastor, 28 de
 * diciembre de 2026): mide las visitas que llegan desde los anuncios.
 *
 * Va SOLO en cuatro paginas generales, sin datos de nadie:
 *   /            Inicio
 *   /calendario  Calendario de entregas
 *   /fila        La fila a pie en vivo (solo numeros)
 *   /preguntas   Preguntas frecuentes
 *
 * Nunca en las que llevan datos o codigos de una persona (/registro,
 * /confirmacion/:id, /cambiar/:id, /pase/:id, /turno, /voluntario/:token)
 * ni en el panel o el escaner. Como la app no recarga al cambiar de
 * pagina, al salir de esas cuatro se apaga la etiqueta (ga-disable-ID) y
 * a Google solo se le manda la direccion sin lo que va despues del "?".
 *
 * No se prende en el modo de ejemplo (?demo=1) ni fuera de la pagina
 * oficial (la base de pruebas, npm run dev): esas visitas no cuentan.
 */

export const ID_ANUNCIOS = 'AW-18647690274'
export const DOMINIO_OFICIAL = 'citas.casadealabanzasd.com'
export const RUTAS_CON_ETIQUETA = ['/', '/calendario', '/fila', '/preguntas']

const SCRIPT = `https://www.googletagmanager.com/gtag/js?id=${ID_ANUNCIOS}`

/** "/calendario/" cuenta como "/calendario". */
function sinDiagonalFinal(ruta) {
  return ruta.length > 1 ? ruta.replace(/\/+$/, '') : ruta
}

/** Si la pagina es una de las cuatro donde va la etiqueta. */
export function llevaEtiqueta(ruta) {
  return RUTAS_CON_ETIQUETA.includes(sinDiagonalFinal(ruta ?? ''))
}

/** Si en esta visita se mide: la pagina oficial y fuera del modo de ejemplo. */
export function seMide({ dominio, demo }) {
  return dominio === DOMINIO_OFICIAL && !demo
}

/** Lo que se le manda a Google de la pagina: sin "?" ni "#". */
export function datosDeLaPagina(origen, ruta) {
  const limpia = sinDiagonalFinal(ruta)
  return { page_location: `${origen}${limpia}`, page_path: limpia }
}

/** Pone el script de Google una sola vez. */
function cargar(ventana) {
  if (ventana.__etiquetaAnuncios) return
  ventana.__etiquetaAnuncios = true

  ventana.dataLayer = ventana.dataLayer || []
  ventana.gtag = function gtag() {
    ventana.dataLayer.push(arguments)
  }
  ventana.gtag('js', new Date())
  ventana.gtag('config', ID_ANUNCIOS, {
    //  Las visitas las mandamos nosotros, con la direccion limpia.
    send_page_view: false,
    allow_google_signals: false,
    allow_ad_personalization_signals: false,
  })

  const script = ventana.document.createElement('script')
  script.async = true
  script.src = SCRIPT
  ventana.document.head.appendChild(script)
}

/**
 * Al cambiar de pagina: en las cuatro, carga la etiqueta (si hace falta) y
 * cuenta la visita; en cualquier otra, la apaga. Devuelve si conto.
 */
export function etiquetaParaPagina(ruta, { ventana = globalThis.window, demo = false } = {}) {
  if (!ventana?.document) return false
  const apagar = `ga-disable-${ID_ANUNCIOS}`

  if (!seMide({ dominio: ventana.location?.hostname, demo }) || !llevaEtiqueta(ruta)) {
    //  Solo hace falta si ya se habia cargado en esta pestana.
    if (ventana.__etiquetaAnuncios) ventana[apagar] = true
    return false
  }

  ventana[apagar] = false
  cargar(ventana)
  ventana.gtag('event', 'page_view', { send_to: ID_ANUNCIOS, ...datosDeLaPagina(ventana.location.origin, ruta) })
  return true
}
