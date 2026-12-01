import { readFileSync, existsSync } from 'node:fs'
import { describe, expect, it, vi } from 'vitest'
import {
  escucharInstalacion,
  instalar,
  manifiestoDeRuta,
  noOfrecerPorUnTiempo,
  ofrecerEnPortada,
  ponerManifiesto,
  registrarServicio,
  sePuedeInstalar,
  suscribirInstalacion,
} from './instalar'

describe('que app se instala en cada pantalla', () => {
  it.each([
    ['/', '/manifest.webmanifest'],
    ['/turno', '/manifest.webmanifest'],
    ['/confirmacion/abc', '/manifest.webmanifest'],
    ['/administracion', '/manifest.webmanifest'],
    ['/admin', '/panel.webmanifest'],
    ['/admin/login', '/panel.webmanifest'],
    ['/admin/horarios', '/panel.webmanifest'],
    ['/escanear', '/panel.webmanifest'],
  ])('%s -> %s', (ruta, manifiesto) => {
    expect(manifiestoDeRuta(ruta)).toBe(manifiesto)
  })

  it('cambia el enlace del manifiesto solo si hace falta', () => {
    const enlace = { href: '/manifest.webmanifest', getAttribute: () => enlace.href, setAttribute: vi.fn((_, v) => (enlace.href = v)) }
    const doc = { querySelector: () => enlace }
    ponerManifiesto('/', doc)
    expect(enlace.setAttribute).not.toHaveBeenCalled()
    ponerManifiesto('/admin/reportes', doc)
    expect(enlace.href).toBe('/panel.webmanifest')
    expect(() => ponerManifiesto('/', { querySelector: () => null })).not.toThrow()
  })
})

describe('el aviso de Chrome', () => {
  it('se guarda, avisa a quien escucha y se usa una sola vez', async () => {
    const escuchas = {}
    escucharInstalacion({ addEventListener: (nombre, f) => (escuchas[nombre] = f) })
    const oyente = vi.fn()
    const quitar = suscribirInstalacion(oyente)

    expect(sePuedeInstalar()).toBe(false)
    const evento = { preventDefault: vi.fn(), prompt: vi.fn(), userChoice: Promise.resolve({ outcome: 'accepted' }) }
    escuchas.beforeinstallprompt(evento)
    expect(evento.preventDefault).toHaveBeenCalled()
    expect(sePuedeInstalar()).toBe(true)
    expect(oyente).toHaveBeenCalled()

    await expect(instalar()).resolves.toBe(true)
    expect(evento.prompt).toHaveBeenCalledTimes(1)
    expect(sePuedeInstalar()).toBe(false)
    await expect(instalar()).resolves.toBe(false)

    escuchas.beforeinstallprompt({ ...evento, preventDefault: vi.fn() })
    escuchas.appinstalled()
    expect(sePuedeInstalar()).toBe(false)
    quitar()
  })

  it('el service worker solo se registra en la pagina publicada', () => {
    const register = vi.fn(() => Promise.resolve())
    const escuchas = {}
    const ventana = { navigator: { serviceWorker: { register } }, addEventListener: (n, f) => (escuchas[n] = f) }
    registrarServicio(ventana, false)
    expect(escuchas.load).toBeUndefined()
    registrarServicio(ventana, true)
    escuchas.load()
    expect(register).toHaveBeenCalledWith('/sw.js')
  })
})

describe('la tarjeta de la portada', () => {
  it('despues de "Ahora no" vuelve a salir hasta los 30 dias', () => {
    const datos = {}
    const guardado = { getItem: (k) => datos[k] ?? null, setItem: (k, v) => (datos[k] = v) }
    const hoy = Date.UTC(2026, 10, 30)
    expect(ofrecerEnPortada(hoy, guardado)).toBe(true)
    noOfrecerPorUnTiempo(hoy, guardado)
    expect(ofrecerEnPortada(hoy + 29 * 864e5, guardado)).toBe(false)
    expect(ofrecerEnPortada(hoy + 31 * 864e5, guardado)).toBe(true)
  })

  it('sin almacenamiento del navegador, se ofrece y no truena', () => {
    const roto = { getItem: () => { throw new Error('no') }, setItem: () => { throw new Error('no') } }
    expect(ofrecerEnPortada(Date.now(), roto)).toBe(true)
    expect(() => noOfrecerPorUnTiempo(Date.now(), roto)).not.toThrow()
  })
})

describe('los manifiestos que lee Chrome', () => {
  const leer = (nombre) => JSON.parse(readFileSync(new URL(`../../public/${nombre}`, import.meta.url), 'utf8'))

  it.each(['manifest.webmanifest', 'panel.webmanifest'])('%s trae lo que pide Chrome para instalar', (nombre) => {
    const m = leer(nombre)
    expect(m.name).toBeTruthy()
    expect(m.short_name).toBeTruthy()
    expect(m.start_url).toMatch(/^\//)
    expect(m.display).toBe('standalone')
    const tamanos = m.icons.map((i) => i.sizes)
    expect(tamanos).toContain('192x192')
    expect(tamanos).toContain('512x512')
    for (const icono of m.icons) {
      expect(existsSync(new URL(`../../public${icono.src}`, import.meta.url)), icono.src).toBe(true)
    }
  })

  it('son dos apps distintas: la de la gente y la del equipo', () => {
    const publico = leer('manifest.webmanifest')
    const panel = leer('panel.webmanifest')
    expect(publico.id).not.toBe(panel.id)
    expect(publico.start_url).toBe('/')
    expect(panel.start_url).toBe('/admin')
  })
})
