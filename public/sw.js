//  Cajita de Bendicion: lo minimo para que Android deje "Agregar a la
//  pantalla de inicio" (src/datos/instalar.js).
//
//  No guarda la app: cada pagina se pide siempre a la red, asi nunca queda
//  una version vieja despues de publicar. Solo si no hay senal, en vez de
//  la pagina de error del navegador sale un aviso sencillo (sin-conexion.html).
//  No toca las llamadas a la base: solo las paginas que se abren.

const CACHE = 'cajita-sin-conexion-v1'
const SIN_CONEXION = '/sin-conexion.html'

self.addEventListener('install', (evento) => {
  evento.waitUntil(caches.open(CACHE).then((cache) => cache.add(SIN_CONEXION)))
  self.skipWaiting()
})

self.addEventListener('activate', (evento) => {
  evento.waitUntil(
    caches
      .keys()
      .then((llaves) => Promise.all(llaves.filter((llave) => llave !== CACHE).map((llave) => caches.delete(llave))))
      .then(() => self.clients.claim()),
  )
})

self.addEventListener('fetch', (evento) => {
  if (evento.request.mode !== 'navigate') return
  evento.respondWith(fetch(evento.request).catch(() => caches.match(SIN_CONEXION)))
})
