import { readFileSync } from 'node:fs'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../lib/supabase', () => ({ supabase: { rpc: vi.fn() } }))

import en from '../i18n/en.json'
import es from '../i18n/es.json'
import vi_ from '../i18n/vi.json'
import { supabase } from '../lib/supabase'
import {
  PASOS_GUIA,
  VERSION_GUIA,
  guiaDeRol,
  marcarGuiaVista,
  pasosDeGuia,
  pasosDeSeccion,
  pasosPendientes,
  versionVista,
  versionVistaLocal,
} from './guia'

//  Un localStorage de mentiras: en las pruebas no hay navegador.
function almacenFalso() {
  const datos = new Map()
  return {
    getItem: (llave) => (datos.has(llave) ? datos.get(llave) : null),
    setItem: (llave, valor) => datos.set(llave, String(valor)),
    removeItem: (llave) => datos.delete(llave),
  }
}

beforeEach(() => {
  supabase.rpc.mockReset()
  vi.stubGlobal('localStorage', almacenFalso())
})

afterEach(() => {
  vi.unstubAllGlobals()
})

const claves = (pasos) => pasos.map((paso) => paso.clave)
const TODAS = ['citasHoy', 'voluntarios', 'horarios', 'pases', 'tarjetas', 'personas', 'reportes', 'avisos', 'equipo', 'permisos', 'escanear']

describe('pasosDeGuia (cada quien ve solo lo que puede usar)', () => {
  it('un voluntario que solo escanea: lo del escáner, sin menú que explicar', () => {
    expect(claves(pasosDeGuia({ rol: 'voluntario', permisos: [], secciones: ['escanear'] }))).toEqual([
      'bienvenida',
      'escanear',
      'colores',
      'deshacer',
      'buscar',
      'elegirFila',
      'dosQr',
      'turnos',
      'listo',
    ])
  })

  it('quien ya vio la primera guía solo ve lo que cambió después', () => {
    const voluntario = pasosDeGuia({ rol: 'voluntario', permisos: [], secciones: ['escanear'] })
    expect(claves(pasosPendientes(voluntario, 1))).toEqual(['buscar', 'elegirFila', 'dosQr', 'turnos'])

    const admin = pasosDeGuia({ rol: 'admin', permisos: [], secciones: ['escanear', 'horarios'] })
    expect(claves(pasosPendientes(admin, 1))).toEqual([
      'menu',
      'buscar',
      'elegirFila',
      'dosQr',
      'turnos',
      'horarios',
      'filaAPie',
    ])
    expect(VERSION_GUIA).toBe(13)
  })

  it('quien ya vio la versión 4 solo ve lo del 6 de octubre, si puede entrar ahí', () => {
    const admin = pasosDeGuia({
      rol: 'admin',
      permisos: [],
      secciones: ['escanear', 'horarios', 'personas', 'pases', 'reportes'],
    })
    expect(claves(pasosPendientes(admin, 4))).toEqual([
      'menu',
      'buscar',
      'turnos',
      'personas',
      'registrar',
      'pases',
      'horarios',
      'filaAPie',
      'reportes',
    ])

    //  Un voluntario que solo escanea: lo de su pantalla, y sin el paso del menú (tiene una sola).
    const voluntario = pasosDeGuia({ rol: 'voluntario', permisos: [], secciones: ['escanear'] })
    expect(claves(pasosPendientes(voluntario, 4))).toEqual(['buscar', 'turnos'])
    expect(claves(pasosPendientes(voluntario, 5))).toEqual(['buscar', 'turnos'])
    //  16 de octubre (versión 7): buscar en vivo y anular turnos.
    expect(claves(pasosPendientes(voluntario, 6))).toEqual(['buscar', 'turnos'])
    //  20 de octubre (versión 8): Voluntarios, solo a quien la ve en su menú.
    //  9 de noviembre (versión 9): el paso de los turnos otra vez, con la ayuda.
    //  4 de diciembre (versión 10): buscar encuentra los pases, y la
    //  credencial de los voluntarios se escanea en "Escanear".
    expect(claves(pasosPendientes(voluntario, 7))).toEqual(['buscar', 'turnos'])
    const conVoluntarios = pasosDeGuia({ rol: 'admin', permisos: [], secciones: ['escanear', 'voluntarios'] })
    expect(claves(pasosPendientes(conVoluntarios, 7))).toEqual(['buscar', 'turnos', 'voluntarios'])
    expect(claves(pasosPendientes(conVoluntarios, 9))).toEqual(['buscar', 'voluntarios'])
    expect(claves(pasosPendientes(voluntario, 8))).toEqual(['buscar', 'turnos'])
    expect(claves(pasosPendientes(voluntario, 9))).toEqual(['buscar'])
    expect(claves(pasosPendientes(voluntario, 10))).toEqual([])
  })

  //  7 de diciembre (versión 11): las plantillas de "Nueva fecha". Solo a
  //  quien entra a Horarios, y a nadie más.
  it('quien ya vio la versión 10 solo ve lo de las plantillas, si entra a Horarios', () => {
    const conHorarios = pasosDeGuia({ rol: 'admin', permisos: [], secciones: ['escanear', 'horarios'] })
    expect(claves(pasosPendientes(conHorarios, 10))).toEqual(['horarios'])
    expect(claves(pasosPendientes(conHorarios, 11))).toEqual(['horarios'])
    const voluntario = pasosDeGuia({ rol: 'voluntario', permisos: [], secciones: ['escanear'] })
    expect(claves(pasosPendientes(voluntario, 10))).toEqual([])
  })

  //  11 de diciembre (versión 12): «Crear el mes» y «Calendario del mes».
  it('quien ya vio la versión 11 solo ve lo de «Crear el mes», si entra a Horarios', () => {
    const conHorarios = pasosDeGuia({ rol: 'admin', permisos: [], secciones: ['escanear', 'horarios'] })
    expect(claves(pasosPendientes(conHorarios, 11))).toEqual(['horarios'])
    expect(claves(pasosPendientes(conHorarios, 12))).toEqual([])
    const voluntario = pasosDeGuia({ rol: 'voluntario', permisos: [], secciones: ['escanear'] })
    expect(claves(pasosPendientes(voluntario, 11))).toEqual([])
  })

  //  Seccion 61: "Agregar persona" esta en Personas, y cada paso sale solo
  //  con su palomita.
  it('en Personas: los recientes con "ver personas" y "Agregar persona" con "registrar personas"', () => {
    const soloRegistra = pasosDeGuia({ rol: 'voluntario', permisos: ['registrar_personas'], secciones: ['escanear', 'personas'] })
    expect(claves(soloRegistra)).toContain('registrar')
    expect(claves(soloRegistra)).not.toContain('personas')

    const soloVe = pasosDeGuia({ rol: 'voluntario', permisos: ['ver_personas'], secciones: ['escanear', 'personas'] })
    expect(claves(soloVe)).toContain('personas')
    expect(claves(soloVe)).not.toContain('registrar')

    const todos = pasosDeGuia({ rol: 'admin', permisos: [], secciones: TODAS })
    expect(claves(pasosDeSeccion(todos, 'personas'))).toEqual(['personas', 'registrar'])
  })

  it('con sus palomitas: el menú, anotar sin cita y citas de hoy', () => {
    const pasos = claves(
      pasosDeGuia({
        rol: 'voluntario',
        permisos: ['ver_citas_del_dia', 'anotar_sin_cita'],
        secciones: ['citasHoy', 'escanear'],
      }),
    )
    expect(pasos).toContain('menu')
    expect(pasos).toContain('sinCita')
    expect(pasos).toContain('citasHoy')
    expect(pasos).not.toContain('horarios')
    expect(pasos).not.toContain('equipo')
  })

  it('versión 13 (23 de diciembre de 2026): las tarjetas impresas, solo a quien ve Tarjetas', () => {
    const admin = pasosDeGuia({ rol: 'admin', permisos: [], secciones: ['escanear', 'pases', 'tarjetas'] })
    expect(claves(pasosPendientes(admin, 12))).toEqual(['tarjetas'])
    const voluntario = pasosDeGuia({ rol: 'voluntario', permisos: ['dar_pases'], secciones: ['escanear', 'pases'] })
    expect(claves(pasosPendientes(voluntario, 12))).toEqual([])
  })

  it('el administrador ve la guía completa, en orden', () => {
    expect(claves(pasosDeGuia({ rol: 'admin', permisos: [], secciones: TODAS }))).toEqual(claves(PASOS_GUIA))
  })

  it('empieza con la bienvenida y termina con "listo"', () => {
    const pasos = claves(pasosDeGuia({ rol: 'voluntario', permisos: [], secciones: ['escanear'] }))
    expect(pasos[0]).toBe('bienvenida')
    expect(pasos.at(-1)).toBe('listo')
  })

  it('cada rol tiene su guía', () => {
    expect(guiaDeRol('admin')).toBe('admin')
    expect(guiaDeRol('voluntario')).toBe('voluntario')
  })
})

describe('pasosDeSeccion (la Ayuda del encabezado: primero lo de esta pantalla)', () => {
  const todos = pasosDeGuia({ rol: 'admin', permisos: [], secciones: TODAS })

  it('en el escáner, solo los pasos del escáner, en su orden', () => {
    const delEscaner = pasosDeSeccion(todos, 'escanear')
    expect(delEscaner.length).toBeGreaterThan(1)
    expect(delEscaner.every((paso) => paso.seccion === 'escanear')).toBe(true)
    expect(claves(delEscaner)).toEqual(claves(todos.filter((paso) => paso.seccion === 'escanear')))
  })

  it('sin bienvenida ni despedida: van directo a lo de la pantalla', () => {
    expect(claves(pasosDeSeccion(todos, 'reportes'))).toEqual(['reportes'])
  })

  it('una pantalla sin pasos propios (o ninguna) abre la guía completa', () => {
    expect(pasosDeSeccion(todos, 'permisos')).toEqual(todos)
    expect(pasosDeSeccion(todos, undefined)).toEqual(todos)
  })
})

describe('pasosPendientes (la primera vez todo; después, solo las novedades)', () => {
  const pasos = [
    { clave: 'a', desde: 1 },
    { clave: 'b', desde: 2 },
    { clave: 'c', desde: 3 },
  ]

  it('quien nunca la vio, la ve completa', () => {
    expect(claves(pasosPendientes(pasos, 0))).toEqual(['a', 'b', 'c'])
  })

  it('quien vio la versión 1, solo lo que cambió después', () => {
    expect(claves(pasosPendientes(pasos, 1))).toEqual(['b', 'c'])
  })

  it('quien vio la última, nada', () => {
    expect(pasosPendientes(pasos, 3)).toEqual([])
  })

  it('la versión de la guía es la del paso más nuevo', () => {
    expect(VERSION_GUIA).toBe(Math.max(...PASOS_GUIA.map((paso) => paso.desde)))
  })
})

describe('versionVista (se guarda por cuenta, en el teléfono y en la base)', () => {
  it('si en este teléfono ya vio la última, ni le pregunta a la base', async () => {
    localStorage.setItem('cajita-guia-voluntario-ana@gmail.com', String(VERSION_GUIA))
    await expect(versionVista('voluntario', 'Ana@gmail.com')).resolves.toBe(VERSION_GUIA)
    expect(supabase.rpc).not.toHaveBeenCalled()
  })

  it('un teléfono compartido no le esconde la guía al segundo voluntario', async () => {
    localStorage.setItem('cajita-guia-voluntario-ana@gmail.com', String(VERSION_GUIA))
    supabase.rpc.mockResolvedValue({ data: [], error: null })
    await expect(versionVista('voluntario', 'luis@gmail.com')).resolves.toBe(0)
  })

  it('si la vio en otro teléfono, lo sabe por la base y lo recuerda aquí', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ guia: 'voluntario', version: VERSION_GUIA }], error: null })
    await expect(versionVista('voluntario', 'ana@gmail.com')).resolves.toBe(VERSION_GUIA)
    expect(versionVistaLocal('voluntario', 'ana@gmail.com')).toBe(VERSION_GUIA)
  })

  it('sin la migración o sin señal: se queda con lo de este teléfono', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'Could not find the function' } })
    await expect(versionVista('admin', 'pastor@gmail.com')).resolves.toBe(0)
  })

  it('sin localStorage (navegador privado): no truena', async () => {
    vi.stubGlobal('localStorage', undefined)
    supabase.rpc.mockResolvedValue({ data: [], error: null })
    await expect(versionVista('admin', 'pastor@gmail.com')).resolves.toBe(0)
  })
})

describe('marcarGuiaVista', () => {
  it('se guarda en el teléfono y en la base', async () => {
    supabase.rpc.mockResolvedValue({ data: VERSION_GUIA, error: null })
    await expect(marcarGuiaVista('admin', 'pastor@gmail.com')).resolves.toBe(true)
    expect(supabase.rpc).toHaveBeenCalledWith('marcar_guia_vista', { p_guia: 'admin', p_version: VERSION_GUIA })
    expect(versionVistaLocal('admin', 'pastor@gmail.com')).toBe(VERSION_GUIA)
  })

  it('si la base falla, al menos queda en el teléfono (y no truena)', async () => {
    supabase.rpc.mockRejectedValue(new Error('sin señal'))
    await expect(marcarGuiaVista('admin', 'pastor@gmail.com')).resolves.toBe(false)
    expect(versionVistaLocal('admin', 'pastor@gmail.com')).toBe(VERSION_GUIA)
  })
})

describe('cada paso tiene su texto y su escena', () => {
  const idiomas = { es, en, vi: vi_ }

  it.each(Object.keys(idiomas))('en %s: título y texto de cada paso, y los botones', (idioma) => {
    const guia = idiomas[idioma].guia
    for (const { clave } of PASOS_GUIA) {
      expect(guia?.pasos?.[clave]?.titulo, `${clave}.titulo (${idioma})`).toBeTruthy()
      expect(guia?.pasos?.[clave]?.texto, `${clave}.texto (${idioma})`).toBeTruthy()
    }
    for (const boton of ['abrir', 'paso', 'anterior', 'siguiente', 'empezar', 'saltar', 'cerrar', 'irAlPaso', 'novedades']) {
      expect(guia?.[boton], `${boton} (${idioma})`).toBeTruthy()
    }
  })

  it('cada paso tiene su dibujo animado', () => {
    const escenas = readFileSync(new URL('../componentes/guia/Escenas.jsx', import.meta.url), 'utf8')
    const lista = escenas.slice(escenas.indexOf('const ESCENAS = {'))
    for (const { clave } of PASOS_GUIA) {
      expect(lista, clave).toMatch(new RegExp(`\\b${clave}: `))
    }
  })
})
