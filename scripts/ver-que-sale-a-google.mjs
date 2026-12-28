//  Que le manda de verdad la pagina a Google (src/datos/anuncios.js).
//
//    npm run build
//    node scripts/ver-que-sale-a-google.mjs
//
//  Abre dist/ en un Chrome aparte como si fuera la pagina oficial, SIN red:
//  la pagina sale del disco, la base se contesta vacia y lo que vaya a Google
//  se anota y se bloquea. Lo unico que se baja es el script de Google. Todos
//  los datos son de mentira. Termina con error si sale un codigo o un dato.
import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { extname, join, resolve } from 'node:path'

const DIST = resolve(process.argv[2] ?? 'dist')
const CHROME = process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe'
const ORIGEN = 'https://citas.casadealabanzasd.com'
const PUERTO = 9400 + Math.floor(Math.random() * 400)
const TIPOS = { '.js': 'text/javascript', '.css': 'text/css', '.html': 'text/html; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png' }

//  Nada de esto debe salir nunca.
const PROHIBIDO = ['CODIGOSECRETO', 'prueba-falsa', '6195550147', 'Persona Falsa', '/registro', '/confirmacion', '/pase', '/turno', '/cambiar']

const CITA_GUARDADA = JSON.stringify([{ token: 'CODIGOSECRETO-guardada', codigo: 'CB-00000', fecha: '2099-01-01', hora: '15:00', nombre: 'Persona Falsa' }])
const LLENAR = `(() => { for (const [q, v] of [['input[type=email]', 'prueba-falsa@example.com'], ['input[type=tel]', '6195550147']]) { const el = document.querySelector(q); if (!el) continue; Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })) } })()`

const PASOS = [
  { nombre: 'Inicio, desde un anuncio', abrir: '/?gclid=CLICDEPRUEBA', ms: 6000, cuenta: true },
  { nombre: 'Calendario', ir: '/calendario', cuenta: true },
  { nombre: 'Registro', ir: '/registro?fecha=2099-01-01&acompanante=1' },
  { nombre: 'Registro, con correo y teléfono escritos', js: LLENAR },
  { nombre: 'Su cita', ir: '/confirmacion/CODIGOSECRETO-cita' },
  { nombre: 'Su pase', ir: '/pase/CODIGOSECRETO-pase' },
  { nombre: 'Preguntas', ir: '/preguntas', cuenta: true },
  { nombre: 'Directo al enlace de su cita', abrir: '/confirmacion/CODIGOSECRETO-directo' },
]

const espera = (ms) => new Promise((r) => setTimeout(r, ms))

if (!existsSync(join(DIST, 'index.html'))) {
  console.error(`No está ${DIST}/index.html. Primero: npm run build`)
  process.exit(1)
}

const perfil = mkdtempSync(join(tmpdir(), 'cajita-google-'))
const chrome = spawn(
  CHROME,
  [
    '--headless=new',
    `--remote-debugging-port=${PUERTO}`,
    `--user-data-dir=${perfil}`,
    '--no-first-run',
    '--disable-background-networking',
    '--disable-sync',
    '--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE www.googletagmanager.com , EXCLUDE 127.0.0.1',
    'about:blank',
  ],
  { stdio: 'ignore' },
)

let mal = 0
try {
  let pestana
  for (let i = 0; i < 40 && !pestana; i++) {
    try {
      pestana = await (await fetch(`http://127.0.0.1:${PUERTO}/json/new?about:blank`, { method: 'PUT' })).json()
    } catch {
      await espera(250)
    }
  }
  const ws = new WebSocket(pestana.webSocketDebuggerUrl)
  await new Promise((r) => (ws.onopen = r))

  let numero = 0
  const pendientes = new Map()
  const envios = []
  let bajoScript = false
  const cmd = (method, params = {}) =>
    new Promise((r) => {
      pendientes.set(++numero, r)
      ws.send(JSON.stringify({ id: numero, method, params }))
    })

  ws.onmessage = ({ data }) => {
    const d = JSON.parse(data)
    if (d.id) return pendientes.get(d.id)?.(d.result ?? d.error)
    if (d.method !== 'Fetch.requestPaused') return
    const { requestId, request } = d.params
    const u = new URL(request.url)
    const contesta = (tipo, cuerpo = '') =>
      cmd('Fetch.fulfillRequest', {
        requestId,
        responseCode: 200,
        responseHeaders: [
          { name: 'content-type', value: tipo },
          { name: 'access-control-allow-origin', value: ORIGEN },
          { name: 'access-control-allow-credentials', value: 'true' },
          { name: 'access-control-allow-headers', value: 'apikey,authorization,content-type,x-client-info,content-profile,accept-profile,prefer' },
        ],
        body: Buffer.from(cuerpo).toString('base64'),
      })

    if (u.origin === ORIGEN) {
      let archivo = join(DIST, decodeURIComponent(u.pathname))
      if (u.pathname.length > 1 && u.pathname.endsWith('/')) archivo = join(archivo, 'index.html')
      if (!extname(archivo) || !existsSync(archivo)) archivo = join(DIST, 'index.html')
      return contesta(TIPOS[extname(archivo)] ?? 'application/octet-stream', readFileSync(archivo))
    }
    if (u.hostname === 'www.googletagmanager.com' && u.pathname === '/gtag/js') {
      bajoScript = true
      return cmd('Fetch.continueRequest', { requestId })
    }
    if (u.hostname.endsWith('supabase.co') || u.hostname === '127.0.0.1') return contesta('application/json', '[]')
    envios.push(request.url + (request.postData ?? ''))
    return contesta('text/plain')
  }

  await cmd('Fetch.enable', { patterns: [{ urlPattern: '*' }] })
  await cmd('Page.enable')
  //  Como si este telefono ya hubiera hecho una cita: sale en Inicio.
  await cmd('Page.addScriptToEvaluateOnNewDocument', {
    source: `try { localStorage.setItem('cajita-mis-citas', ${JSON.stringify(CITA_GUARDADA)}) } catch {}`,
  })
  const js = async (expression) => (await cmd('Runtime.evaluate', { expression, returnByValue: true })).result?.value

  let contadas = 0
  for (const paso of PASOS) {
    envios.length = 0
    if (paso.abrir) await cmd('Page.navigate', { url: ORIGEN + paso.abrir })
    //  Igual que al tocar un enlace dentro de la app: no recarga.
    if (paso.ir) await js(`history.pushState({ idx: 1, key: String(Math.random()) }, '', ${JSON.stringify(paso.ir)}); dispatchEvent(new PopStateEvent('popstate', { state: history.state }))`)
    if (paso.js) await js(paso.js)
    await espera(paso.ms ?? 4000)

    const todo = envios.map((e) => e.replace(/%25/g, '%').replace(/(%[0-9a-f]{2})+/gi, (x) => { try { return decodeURIComponent(x) } catch { return x } }))
    const salio = PROHIBIDO.filter((p) => todo.some((e) => e.includes(p)))
    if (salio.length) mal++
    if (paso.cuenta && todo.length) contadas++
    console.log(`${salio.length ? '  MAL' : '  ok '}  ${paso.nombre}: ${todo.length} envíos a Google${salio.length ? `. SALE: ${salio.join(', ')}` : ''}`)
  }

  console.log(`\nEl script de Google ${bajoScript ? 'sí' : 'NO'} cargó; contó ${contadas} de ${PASOS.filter((p) => p.cuenta).length} páginas generales.`)
  console.log(mal ? `MAL: en ${mal} pasos salió algo que no debe salir. No publicar.` : 'Bien: no salió ningún código ni dato de la gente.')
  ws.close()
} finally {
  chrome.kill()
  await espera(500)
  try {
    rmSync(perfil, { recursive: true, force: true })
  } catch {
    //  Chrome todavia lo tiene abierto: es una carpeta temporal.
  }
}
process.exit(mal ? 1 : 0)
