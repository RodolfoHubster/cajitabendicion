/**
 * La etiqueta de Google Ads (Google Ad Grants, pedido del pastor, 28 de
 * diciembre de 2026): cuenta las visitas que llegan desde los anuncios.
 *
 * Va SOLO en cuatro paginas generales: Inicio, Calendario, la fila en vivo y
 * Preguntas. Nunca en las que llevan datos o codigos de una persona ni en el
 * panel.
 *
 * Por que en un marco aparte y no en la pagina: la app no recarga al cambiar
 * de pantalla, y el script de Google, una vez cargado, manda solo cada cambio
 * de direccion (/confirmacion/<codigo>, /pase/<codigo>). No hay forma de
 * apagarlo: "ga-disable" solo sirve para Analytics. Asi se publico unos
 * minutos el 27 de diciembre y se quito. En el marco (public/medicion/) el
 * script vive en otra pagina: no ve los cambios de direccion ni lo que se
 * escribe, y al salir de las cuatro se quita con todo y marco.
 *
 * Antes de tocar esto: scripts/ver-que-sale-a-google.mjs abre la app en
 * Chrome y ensena lo que de verdad se manda. Las pruebas de Vitest no lo ven.
 *
 * No se prende en el modo de ejemplo (?demo=1) ni fuera de la pagina oficial
 * (la base de pruebas, npm run dev).
 */

export const ID_ANUNCIOS = 'AW-18647690274'
export const DOMINIO_OFICIAL = 'citas.casadealabanzasd.com'
export const RUTAS_CON_ETIQUETA = ['/', '/calendario', '/fila', '/preguntas']

const ID_MARCO = 'medicion-anuncios'

/** Lo unico de la direccion que pasa: el clic del anuncio, que pone Google. */
const DEL_ANUNCIO = ['gclid', 'gbraid', 'wbraid']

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

/** La direccion del marco: que pagina es y, si vino de un anuncio, su clic. */
export function direccionDelMarco(ruta, busqueda = '') {
  const de = new URLSearchParams(busqueda)
  const a = new URLSearchParams({ p: sinDiagonalFinal(ruta) })
  for (const clave of DEL_ANUNCIO) if (de.get(clave)) a.set(clave, de.get(clave))
  return `/medicion/?${a}`
}

/**
 * Al cambiar de pagina: quita el marco anterior y, en las cuatro, pone uno
 * nuevo que cuenta la visita. Devuelve si conto.
 */
export function etiquetaParaPagina(ruta, { ventana = globalThis.window, demo = false } = {}) {
  if (!ventana?.document) return false
  ventana.document.getElementById(ID_MARCO)?.remove()

  if (!seMide({ dominio: ventana.location?.hostname, demo }) || !llevaEtiqueta(ruta)) return false

  const marco = ventana.document.createElement('iframe')
  marco.id = ID_MARCO
  marco.hidden = true
  marco.title = 'Medición de anuncios'
  marco.referrerPolicy = 'origin'
  marco.src = direccionDelMarco(ruta, ventana.location.search)
  ventana.document.body.appendChild(marco)
  return true
}
