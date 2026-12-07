import { describe, expect, it } from 'vitest'
import { GRUPOS, SECCIONES, menuPorGrupos, seccionActual, seccionesVisibles } from './menu'
import { CLAVES_PERMISOS, PERMISOS_POR_PERSONA } from '../datos/permisos'

const TODOS = [...CLAVES_PERMISOS, ...PERMISOS_POR_PERSONA]
import en from '../i18n/en.json'
import es from '../i18n/es.json'
import vi from '../i18n/vi.json'

describe('quién ve qué en el menú', () => {
  it('el administrador ve todas las secciones', () => {
    expect(seccionesVisibles('admin', TODOS)).toHaveLength(SECCIONES.length)
  })

  it('un voluntario sin palomitas solo escanea, como antes', () => {
    expect(seccionesVisibles('voluntario', []).map((s) => s.clave)).toEqual(['escanear'])
  })

  it('con una palomita aparece su sección, y nada más', () => {
    expect(seccionesVisibles('voluntario', ['ver_reportes']).map((s) => s.clave)).toEqual(['escanear', 'reportes'])
  })

  //  La regla del pastor: aunque se prendan todas.
  it('ni con todas las palomitas, un voluntario ve equipo, horarios ni permisos', () => {
    const claves = seccionesVisibles('voluntario', CLAVES_PERMISOS).map((s) => s.clave)

    expect(claves).not.toContain('equipo')
    expect(claves).not.toContain('horarios')
    expect(claves).not.toContain('permisos')
    //  Voluntarios no es una palomita para todos: es de cada persona (seccion 49).
    expect(claves).not.toContain('voluntarios')
  })

  it('quien "atiende voluntarios" ve Voluntarios, y nada más', () => {
    expect(seccionesVisibles('voluntario', ['atender_voluntarios']).map((s) => s.clave)).toEqual([
      'escanear',
      'voluntarios',
    ])
  })

  it('el administrador ve Voluntarios aunque la base todavía no mande esa palomita', () => {
    expect(seccionesVisibles('admin', CLAVES_PERMISOS).map((s) => s.clave)).toContain('voluntarios')
    expect(seccionesVisibles('admin', [])).toHaveLength(SECCIONES.length)
  })

  it('quien no es del personal no ve nada', () => {
    expect(seccionesVisibles(null, CLAVES_PERMISOS)).toEqual([])
  })

  //  Seccion 61: "Registrar persona" vive en Personas ("Agregar persona").
  it('quien solo registra personas ve Personas, para agregar', () => {
    expect(seccionesVisibles('voluntario', ['registrar_personas']).map((s) => s.clave)).toEqual([
      'escanear',
      'personas',
    ])
  })

  it('quien solo da pases preferentes ve Pases', () => {
    expect(seccionesVisibles('voluntario', ['dar_pase_preferente']).map((s) => s.clave)).toEqual(['escanear', 'pases'])
  })

  it('"Registrar persona" ya no está en el menú', () => {
    expect(SECCIONES.map((s) => s.clave)).not.toContain('registrar')
  })
})

describe('el menú por secciones', () => {
  it('cada sección está en un grupo que existe', () => {
    for (const seccion of SECCIONES) expect(GRUPOS, seccion.a).toContain(seccion.grupo)
  })

  it('arriba lo del día de la entrega, con Escanear primero', () => {
    const grupos = menuPorGrupos(seccionesVisibles('admin', TODOS))
    expect(grupos.map((g) => g.grupo)).toEqual(['dia', 'personas', 'preparar', 'numeros', 'administracion'])
    expect(grupos[0].secciones.map((s) => s.clave)).toEqual(['escanear', 'citasHoy', 'voluntarios'])
    expect(grupos[2].secciones.map((s) => s.clave)).toEqual(['horarios', 'avisos', 'codigosQr'])
    expect(grupos[4].secciones.map((s) => s.clave)).toEqual(['equipo', 'permisos'])
  })

  it('un grupo sin secciones no sale', () => {
    const grupos = menuPorGrupos(seccionesVisibles('voluntario', ['ver_reportes']))
    expect(grupos.map((g) => g.grupo)).toEqual(['dia', 'numeros'])
  })

  it('cada grupo tiene su nombre en los tres idiomas', () => {
    for (const grupo of GRUPOS) {
      for (const textos of [es, en, vi]) expect(textos.nav.grupos?.[grupo], grupo).toBeTruthy()
    }
  })
})

describe('el nombre del botón del menú', () => {
  const todas = seccionesVisibles('admin', CLAVES_PERMISOS)

  it.each([
    ['/admin', 'citasHoy'],
    ['/admin/permisos', 'permisos'],
    ['/admin/equipo', 'equipo'],
    ['/escanear', 'escanear'],
  ])('en %s dice %s', (ruta, clave) => {
    expect(seccionActual(todas, ruta)?.clave).toBe(clave)
  })

  //  '/admin' es exacta: si no, se quedaria pegada en todas las pantallas
  //  del panel, porque todas empiezan con '/admin'.
  it('no se queda pegada en "Citas de hoy"', () => {
    expect(seccionActual(todas, '/admin/reportes')?.clave).toBe('reportes')
  })

  it('en una ruta que no está en el menú, no inventa una sección', () => {
    expect(seccionActual(todas, '/admin/citas-hoy')).toBeUndefined()
    expect(seccionActual(todas, '/')).toBeUndefined()
    expect(seccionActual(todas, null)).toBeUndefined()
  })

  it('solo ofrece secciones que el de enfrente puede ver', () => {
    const suyas = seccionesVisibles('voluntario', [])
    expect(seccionActual(suyas, '/admin/permisos')).toBeUndefined()
  })
})

describe('el menú y los textos', () => {
  it('cada sección tiene su nombre en los tres idiomas', () => {
    for (const { clave } of SECCIONES) {
      for (const [idioma, textos] of [
        ['es', es],
        ['en', en],
        ['vi', vi],
      ]) {
        expect(textos.nav[clave], `nav.${clave} (${idioma})`).toBeTruthy()
      }
    }

    // Lo que dice el botón cuando no se sabe en qué sección se está.
    expect(es.nav.menu && en.nav.menu && vi.nav.menu).toBeTruthy()
  })

  //  Una palomita inventada deja la sección invisible para siempre y sin
  //  decir por qué.
  it('las secciones usan palomitas que existen', () => {
    //  Una seccion puede pedir cualquiera de varias (seccion 61).
    const usadas = SECCIONES.filter((s) => s.permiso).flatMap((s) => [].concat(s.permiso))

    expect(usadas.length).toBeGreaterThan(0)
    //  Las de cada persona (sección 49) también existen, aunque no estén en Permisos.
    for (const clave of usadas) expect(TODOS).toContain(clave)
  })

  it('ninguna sección se queda sin candado', () => {
    for (const seccion of SECCIONES) {
      expect(Boolean(seccion.roles) || Boolean(seccion.permiso), seccion.a).toBe(true)
    }
  })
})
