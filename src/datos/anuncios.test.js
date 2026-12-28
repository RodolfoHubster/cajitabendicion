import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import {
  DOMINIO_OFICIAL,
  ID_ANUNCIOS,
  RUTAS_CON_ETIQUETA,
  datosDeLaPagina,
  etiquetaParaPagina,
  llevaEtiqueta,
  seMide,
} from './anuncios'

//  Una ventana de mentira: cuenta los <script> que se agregan.
function ventanaFalsa(hostname = DOMINIO_OFICIAL) {
  const scripts = []
  return {
    scripts,
    location: { hostname, origin: `https://${hostname}` },
    document: {
      createElement: () => ({}),
      head: { appendChild: (s) => scripts.push(s) },
    },
  }
}

const eventos = (v) => v.dataLayer.map((args) => Array.from(args))
const vistas = (v) => eventos(v).filter(([tipo, nombre]) => tipo === 'event' && nombre === 'page_view')
const APAGADA = `ga-disable-${ID_ANUNCIOS}`

describe('la etiqueta de Google Ads', () => {
  it('es la que mandó el pastor', () => {
    expect(ID_ANUNCIOS).toBe('AW-18647690274')
  })

  it('va solo en Inicio, Calendario, Fila en vivo y Preguntas', () => {
    expect(RUTAS_CON_ETIQUETA).toEqual(['/', '/calendario', '/fila', '/preguntas'])
    for (const ruta of RUTAS_CON_ETIQUETA) expect(llevaEtiqueta(ruta), ruta).toBe(true)
    expect(llevaEtiqueta('/calendario/')).toBe(true)
  })

  it('nunca en una página con datos o códigos de una persona, ni en el panel', () => {
    for (const ruta of [
      '/registro',
      '/confirmacion/abc123',
      '/cambiar/abc123',
      '/pase/abc123',
      '/turno',
      '/a-pie',
      '/horarios/2026-12-28',
      '/voluntario/tok',
      '/privacidad',
      '/quienes-somos',
      '/video',
      '/admin',
      '/admin/personas',
      '/escanear',
      '/calendario/otra',
      '/preguntas-x',
      '',
    ]) {
      expect(llevaEtiqueta(ruta), ruta).toBe(false)
    }
  })

  it('solo en la página oficial y fuera del modo de ejemplo', () => {
    expect(seMide({ dominio: DOMINIO_OFICIAL, demo: false })).toBe(true)
    expect(seMide({ dominio: DOMINIO_OFICIAL, demo: true })).toBe(false)
    expect(seMide({ dominio: 'localhost', demo: false })).toBe(false)
    expect(seMide({ dominio: 'cajitabendicion.pages.dev', demo: false })).toBe(false)
  })

  it('a Google le manda la dirección sin lo que va después del "?" ni del "#"', () => {
    expect(datosDeLaPagina('https://citas.casadealabanzasd.com', '/calendario/')).toEqual({
      page_location: 'https://citas.casadealabanzasd.com/calendario',
      page_path: '/calendario',
    })
  })

  it('en Inicio carga el script una vez y cuenta cada visita', () => {
    const v = ventanaFalsa()
    expect(etiquetaParaPagina('/', { ventana: v })).toBe(true)
    expect(etiquetaParaPagina('/calendario', { ventana: v })).toBe(true)

    expect(v.scripts).toHaveLength(1)
    expect(v.scripts[0].src).toBe(`https://www.googletagmanager.com/gtag/js?id=${ID_ANUNCIOS}`)
    expect(v.scripts[0].async).toBe(true)

    const config = eventos(v).find(([tipo]) => tipo === 'config')
    expect(config[1]).toBe(ID_ANUNCIOS)
    expect(config[2]).toMatchObject({ send_page_view: false, allow_ad_personalization_signals: false })

    expect(vistas(v).map(([, , datos]) => datos.page_path)).toEqual(['/', '/calendario'])
    expect(v[APAGADA]).toBe(false)
  })

  it('al pasar a una página con datos se apaga y no cuenta; al volver, se prende', () => {
    const v = ventanaFalsa()
    etiquetaParaPagina('/', { ventana: v })
    expect(etiquetaParaPagina('/confirmacion/abc123', { ventana: v })).toBe(false)
    expect(v[APAGADA]).toBe(true)
    expect(vistas(v)).toHaveLength(1)

    etiquetaParaPagina('/preguntas', { ventana: v })
    expect(v[APAGADA]).toBe(false)
    expect(vistas(v).map(([, , datos]) => datos.page_path)).toEqual(['/', '/preguntas'])
  })

  it('si se entra por una página con datos, no carga nada', () => {
    const v = ventanaFalsa()
    expect(etiquetaParaPagina('/pase/abc123', { ventana: v })).toBe(false)
    expect(v.scripts).toHaveLength(0)
    expect(v.dataLayer).toBeUndefined()
  })

  it('en el modo de ejemplo y fuera de la página oficial no carga nada', () => {
    const demo = ventanaFalsa()
    expect(etiquetaParaPagina('/', { ventana: demo, demo: true })).toBe(false)
    expect(demo.scripts).toHaveLength(0)

    const local = ventanaFalsa('localhost')
    expect(etiquetaParaPagina('/', { ventana: local })).toBe(false)
    expect(local.scripts).toHaveLength(0)
  })

  it('no está metida a mano en index.html (ahí saldría en todas las páginas)', () => {
    const html = readFileSync(new URL('../../index.html', import.meta.url), 'utf8')
    expect(html).not.toMatch(/googletagmanager|gtag|AW-\d/)
  })
})
