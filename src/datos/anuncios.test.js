import { readFileSync, readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'
import {
  DOMINIO_OFICIAL,
  ID_ANUNCIOS,
  RUTAS_CON_ETIQUETA,
  direccionDelMarco,
  etiquetaParaPagina,
  llevaEtiqueta,
  seMide,
} from './anuncios'

//  Lo que de verdad sale del navegador no se ve aqui: eso lo revisa
//  scripts/ver-que-sale-a-google.mjs.

//  Una ventana de mentira: guarda los marcos que estan puestos.
function ventanaFalsa({ hostname = DOMINIO_OFICIAL, search = '' } = {}) {
  const marcos = []
  return {
    marcos,
    location: { hostname, search },
    document: {
      createElement: (tipo) => {
        const marco = { tipo, remove: () => marcos.splice(marcos.indexOf(marco), 1) }
        return marco
      },
      getElementById: (id) => marcos.find((m) => m.id === id) ?? null,
      body: { appendChild: (m) => marcos.push(m) },
    },
  }
}

const CON_DATOS = [
  '/registro',
  '/confirmacion/abc123',
  '/cambiar/abc123',
  '/pase/abc123',
  '/turno',
  '/a-pie',
  '/horarios/2026-12-28',
  '/voluntario/tok',
  '/privacidad',
  '/video',
  '/admin',
  '/admin/personas',
  '/admin/tarjetas',
  '/escanear',
  '/calendario/otra',
  '/preguntas-x',
  '',
]

describe('la etiqueta de Google Ads', () => {
  it('va solo en Inicio, Calendario, Fila en vivo y Preguntas', () => {
    expect(RUTAS_CON_ETIQUETA).toEqual(['/', '/calendario', '/fila', '/preguntas'])
    for (const ruta of RUTAS_CON_ETIQUETA) expect(llevaEtiqueta(ruta), ruta).toBe(true)
    expect(llevaEtiqueta('/calendario/')).toBe(true)
    for (const ruta of CON_DATOS) expect(llevaEtiqueta(ruta), ruta).toBe(false)
  })

  it('solo en la página oficial y fuera del modo de ejemplo', () => {
    expect(seMide({ dominio: DOMINIO_OFICIAL, demo: false })).toBe(true)
    expect(seMide({ dominio: DOMINIO_OFICIAL, demo: true })).toBe(false)
    expect(seMide({ dominio: 'localhost', demo: false })).toBe(false)
    expect(seMide({ dominio: 'cajitabendicion.pages.dev', demo: false })).toBe(false)

    const demo = ventanaFalsa()
    expect(etiquetaParaPagina('/', { ventana: demo, demo: true })).toBe(false)
    expect(demo.marcos).toHaveLength(0)
  })

  it('de la dirección solo pasa el clic del anuncio, nada más', () => {
    expect(direccionDelMarco('/calendario/', '?gclid=X1&nombre=Ana&token=abc')).toBe('/medicion/?p=%2Fcalendario&gclid=X1')
    expect(direccionDelMarco('/')).toBe('/medicion/?p=%2F')
  })

  it('pone un solo marco escondido, y lo cambia al pasar de página', () => {
    const v = ventanaFalsa({ search: '?gclid=X1' })
    expect(etiquetaParaPagina('/', { ventana: v })).toBe(true)
    expect(v.marcos).toHaveLength(1)
    expect(v.marcos[0]).toMatchObject({ tipo: 'iframe', hidden: true, referrerPolicy: 'origin', src: '/medicion/?p=%2F&gclid=X1' })

    v.location.search = ''
    expect(etiquetaParaPagina('/calendario', { ventana: v })).toBe(true)
    expect(v.marcos.map((m) => m.src)).toEqual(['/medicion/?p=%2Fcalendario'])
  })

  it('al pasar a una página con datos el marco se quita', () => {
    for (const ruta of CON_DATOS) {
      const v = ventanaFalsa()
      etiquetaParaPagina('/', { ventana: v })
      expect(etiquetaParaPagina(ruta, { ventana: v }), ruta).toBe(false)
      expect(v.marcos, ruta).toHaveLength(0)
    }
  })

  it('la página del marco usa la misma etiqueta y las mismas cuatro páginas', () => {
    const html = readFileSync(new URL('../../public/medicion/index.html', import.meta.url), 'utf8')
    expect(html).toContain(`var ID = '${ID_ANUNCIOS}'`)
    expect(html).toContain(`var PAGINAS = [${RUTAS_CON_ETIQUETA.map((r) => `'${r}'`).join(', ')}]`)
    expect(html).toContain("ad_personalization: 'denied'")
  })

  it('el script de Google no está en ningún otro lado: ahí vería los códigos de la gente', () => {
    const src = fileURLToPath(new URL('..', import.meta.url))
    const conGoogle = readdirSync(src, { recursive: true })
      .filter((f) => /\.jsx?$/.test(f) && !f.endsWith('anuncios.test.js'))
      .filter((f) => /googletagmanager|gtag\(/.test(readFileSync(`${src}/${f}`, 'utf8')))
    expect(conGoogle).toEqual([])
    expect(readFileSync(new URL('../../index.html', import.meta.url), 'utf8')).not.toMatch(/googletagmanager|gtag|AW-\d/)
  })
})
