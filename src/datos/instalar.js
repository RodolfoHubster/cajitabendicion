/**
 * "Agregar a la pantalla de inicio" (30 de noviembre de 2026).
 *
 * En Android, Chrome deja instalar la pagina como si fuera una app cuando
 * tiene manifiesto (public/manifest.webmanifest) y un service worker que
 * atiende las paginas (public/sw.js). Antes de ofrecerlo avisa con el
 * evento beforeinstallprompt: aqui se guarda ese aviso para mostrar
 * nuestro propio boton, y al tocarlo se abre la ventana de Chrome.
 *
 * En iPhone ese aviso no existe y el boton no sale (alla se agrega desde
 * Compartir, con el apple-touch-icon de index.html).
 *
 * Son dos apps: la de la gente abre en / y la del equipo en /admin (el
 * voluntario que no ve Citas de hoy cae en el escaner). El enlace al
 * manifiesto cambia con la pantalla en la que se esta.
 */

const LLAVE_AHORA_NO = 'cajita-instalar-ahora-no'
const DIAS_SIN_OFRECER = 30

let aviso = null
const oyentes = new Set()
const avisar = () => oyentes.forEach((oyente) => oyente())

/** El manifiesto que toca en esa pantalla: el del panel o el de la gente. */
export function manifiestoDeRuta(ruta) {
  const r = String(ruta ?? '')
  const delEquipo = r === '/admin' || r.startsWith('/admin/') || r === '/escanear' || r.startsWith('/escanear/')
  return delEquipo ? '/panel.webmanifest' : '/manifest.webmanifest'
}

export function ponerManifiesto(ruta, doc = globalThis.document) {
  const enlace = doc?.querySelector?.('link[rel="manifest"]')
  const href = manifiestoDeRuta(ruta)
  if (enlace && enlace.getAttribute('href') !== href) enlace.setAttribute('href', href)
}

/** Si ya se esta usando como app (abierta desde la pantalla de inicio). */
export function yaEsApp(ventana = globalThis) {
  try {
    return Boolean(ventana.matchMedia?.('(display-mode: standalone)').matches || ventana.navigator?.standalone)
  } catch {
    return false
  }
}

/** Se llama una vez, antes de pintar: el aviso de Chrome puede llegar muy pronto. */
export function escucharInstalacion(ventana = globalThis) {
  ventana.addEventListener?.('beforeinstallprompt', (evento) => {
    evento.preventDefault()
    aviso = evento
    avisar()
  })
  ventana.addEventListener?.('appinstalled', () => {
    aviso = null
    avisar()
  })
}

export function suscribirInstalacion(oyente) {
  oyentes.add(oyente)
  return () => oyentes.delete(oyente)
}

export function sePuedeInstalar() {
  return aviso !== null
}

/** Abre la ventana de Chrome. true si la persona acepto. */
export async function instalar() {
  const evento = aviso
  if (!evento) return false
  //  Cada aviso sirve una sola vez; si dice que no, Chrome manda otro despues.
  aviso = null
  avisar()
  await evento.prompt()
  const eleccion = await evento.userChoice
  return eleccion?.outcome === 'accepted'
}

/** Solo en la pagina publicada: en desarrollo, Vite y el service worker se estorban. */
export function registrarServicio(ventana = globalThis, publicada = import.meta.env.PROD) {
  if (!publicada || !ventana.navigator?.serviceWorker) return
  ventana.addEventListener?.('load', () => {
    ventana.navigator.serviceWorker.register('/sw.js').catch(() => {})
  })
}

function almacen() {
  try {
    return globalThis.localStorage ?? null
  } catch {
    return null
  }
}

/** La tarjeta de la portada: no despues de "Ahora no", por 30 dias. */
export function ofrecerEnPortada(ahora = Date.now(), guardado = almacen()) {
  try {
    const cuando = Number(guardado?.getItem(LLAVE_AHORA_NO))
    return !cuando || ahora - cuando > DIAS_SIN_OFRECER * 864e5
  } catch {
    return true
  }
}

export function noOfrecerPorUnTiempo(ahora = Date.now(), guardado = almacen()) {
  try {
    guardado?.setItem(LLAVE_AHORA_NO, String(ahora))
  } catch {
    //  Sin almacenamiento: se vuelve a ofrecer la proxima vez, nada mas.
  }
}
