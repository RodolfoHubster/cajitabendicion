import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../lib/supabase', () => ({ supabase: { rpc: vi.fn() } }))
//  jsQR no hace falta aqui: estas pruebas son de las llamadas a la base.
vi.mock('jsqr', () => ({ default: vi.fn() }))

import es from '../i18n/es.json'
import { supabase } from '../lib/supabase'
import {
  CODIGOS_ANULAR,
  MS_RECIEN_ENTREGADO,
  anularEntrega,
  buscarParaEscaneo,
  pasesParaEscaneo,
  registrarEntregaPasePorCodigo,
  clasificarErrorCamara,
  cuentaDeLista,
  listaParaEscaneo,
  cajasDeHoy,
  yaRecibio,
  MS_DESHACER_PROPIA,
  entregaDirecta,
  esRecienEntregado,
  zonaVisible,
  previaPorError,
  queEsElQR,
} from './escaneo'

describe('cajasDeHoy', () => {
  beforeEach(() => supabase.rpc.mockReset())

  it('pregunta por la fila del escaner y devuelve los tres numeros', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ cajas: 143, cajas_fila: 98, faltan_fila: 37 }], error: null })
    await expect(cajasDeHoy('carro')).resolves.toEqual({ cajas: 143, cajas_fila: 98, faltan_fila: 37 })
    expect(supabase.rpc).toHaveBeenCalledWith('cajas_de_hoy', { p_fila: 'carro' })
  })

  it('una fila rara pregunta por todas; sin respuesta, ceros', async () => {
    supabase.rpc.mockResolvedValue({ data: [], error: null })
    await expect(cajasDeHoy('ambas')).resolves.toEqual({ cajas: 0, cajas_fila: 0, faltan_fila: 0 })
    expect(supabase.rpc).toHaveBeenCalledWith('cajas_de_hoy', { p_fila: null })
  })
})

beforeEach(() => {
  supabase.rpc.mockReset()
})

describe('deshacer una entrega marcada por error', () => {
  it('manda el código y el motivo', async () => {
    supabase.rpc.mockResolvedValue({ data: 'ANULADA', error: null })

    await expect(anularEntrega('CB-4871', 'Era otra persona')).resolves.toBe('ANULADA')
    expect(supabase.rpc).toHaveBeenCalledWith('anular_entrega', { p_codigo: 'CB-4871', p_motivo: 'Era otra persona' })
  })

  it.each(CODIGOS_ANULAR)('%s llega tal cual y tiene su mensaje en los tres idiomas', async (codigo) => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: `P0001: ${codigo}` } })
    await expect(anularEntrega('CB-4871', 'x')).rejects.toThrow(codigo)
    expect(es.deshacer.errores[codigo]).toBeTruthy()
  })

  it('sin la palomita, SIN_PERMISO', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { code: '42501', message: 'SIN_PERMISO' } })
    await expect(anularEntrega('CB-4871', 'x')).rejects.toThrow('SIN_PERMISO')
  })

  it('en el iPhone sin señal, SIN_CONEXION (no "error desconocido")', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'TypeError: Load failed' } })
    await expect(anularEntrega('CB-4871', 'x')).rejects.toThrow('SIN_CONEXION')
  })
})

describe('la lista del día (carros)', () => {
  it('trae la gente de hoy, y si es de la otra fila lo dice', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ nombre: 'Ana', codigo_corto: 'CB-1', estado: 'reservada' }], error: null })
    await expect(listaParaEscaneo()).resolves.toHaveLength(1)
    expect(supabase.rpc).toHaveBeenLastCalledWith('lista_para_escaneo', {})
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'P0001: OTRA_FILA' } })
    await expect(listaParaEscaneo()).rejects.toThrow('OTRA_FILA')
    supabase.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'x' } })
    await expect(listaParaEscaneo()).rejects.toThrow('FUNCION_NO_INSTALADA')
  })

  it('cuántos faltan', () => {
    const lista = [{ estado: 'reservada' }, { estado: 'entregada' }, { estado: 'llego' }]
    expect(cuentaDeLista(lista)).toEqual({ total: 3, recibieron: 1, faltan: 2 })
    expect(cuentaDeLista(null)).toEqual({ total: 0, recibieron: 0, faltan: 0 })
    expect(yaRecibio(lista[1])).toBe(true)
    expect(yaRecibio(lista[0])).toBe(false)
  })
})

describe('buscar', () => {
  it('manda lo que se le da; sin resultados, lista vacía', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: null })
    await expect(buscarParaEscaneo('CB-4871')).resolves.toEqual([])
    expect(supabase.rpc).toHaveBeenCalledWith('buscar_para_escaneo', { p_texto: 'CB-4871' })
  })
})

describe('por qué no arrancó la cámara', () => {
  it.each([
    ['NotAllowedError', 'SIN_PERMISO'],
    ['PermissionDeniedError', 'SIN_PERMISO'],
    ['NotReadableError', 'CAMARA_OCUPADA'],
    ['TrackStartError', 'CAMARA_OCUPADA'],
    ['NotFoundError', 'SIN_CAMARA'],
    ['OverconstrainedError', 'SIN_CAMARA'],
    ['NotSupportedError', 'SIN_HTTPS'],
    ['CualquierOtro', 'ERROR_CAMARA'],
  ])('%s -> %s, con su mensaje', (nombre, codigo) => {
    expect(clasificarErrorCamara({ name: nombre }, true)).toBe(codigo)
    expect(es.escaneo.camara[codigo]).toBeTruthy()
  })

  it('en un sitio sin https, se dice eso', () => {
    expect(clasificarErrorCamara({ name: 'TypeError' }, false)).toBe('SIN_HTTPS')
  })

  it('los dos casos que se arreglan a mano traen sus pasos', () => {
    expect(es.escaneo.camara.comoArreglar.SIN_PERMISO).toBeTruthy()
    expect(es.escaneo.camara.comoArreglar.CAMARA_OCUPADA).toBeTruthy()
  })
})

describe('la cámara vuelve a leer el QR que se acaba de entregar', () => {
  const ultima = { token: 'abc', nombre: 'María P.', momento: 1_000_000 }

  it('el mismo código al rato: es el que se acaba de entregar, no un intento repetido', () => {
    expect(esRecienEntregado(ultima, 'abc', 1_000_000 + 5_000)).toBe(true)
  })

  it('pasado el minuto, ya se revisa en la base como siempre', () => {
    expect(esRecienEntregado(ultima, 'abc', 1_000_000 + MS_RECIEN_ENTREGADO)).toBe(false)
  })

  it('otro código, o nada entregado todavía: se revisa normal', () => {
    expect(esRecienEntregado(ultima, 'otro', 1_000_000 + 5_000)).toBe(false)
    expect(esRecienEntregado(null, 'abc')).toBe(false)
  })
})

describe('sin señal no es "código no reconocido"', () => {
  it('sin conexión se dice así: el código puede estar bien', () => {
    expect(previaPorError('SIN_CONEXION')).toBe('SIN_CONEXION')
    expect(es.escaneo.resultado.SIN_CONEXION).toBeTruthy()
  })

  it('una falla nunca es "no reconocido": la sesión cerrada se dice, lo demás se vuelve a revisar', () => {
    expect(previaPorError('SIN_PERMISO')).toBe('SIN_SESION')
    expect(previaPorError('ERROR_DESCONOCIDO')).toBe('NO_SE_PUDO_REVISAR')
    expect(previaPorError('FUNCION_NO_INSTALADA')).toBe('NO_SE_PUDO_REVISAR')
    expect(previaPorError(undefined)).toBe('NO_SE_PUDO_REVISAR')
    for (const clave of ['SIN_SESION', 'NO_SE_PUDO_REVISAR']) {
      expect(es.escaneo.resultado[clave]).toBeTruthy()
      expect(es.escaneo.explicacion[clave]).toBeTruthy()
    }
  })
})

describe('queEsElQR (un QR que no es de ninguna cita)', () => {
  it('el cartel de la entrada, desde cualquier dirección del sistema', () => {
    expect(queEsElQR('https://citas.casadealabanzasd.com/turno', 'otro')).toEqual({ tipo: 'CARTEL_TURNO' })
    expect(queEsElQR('https://cajitabendicion.pages.dev/a-pie/', 'otro')).toEqual({ tipo: 'CARTEL_TURNO' })
    expect(queEsElQR('http://localhost:5176/turno?demo=1', 'localhost')).toEqual({ tipo: 'CARTEL_TURNO' })
  })

  it('otra página del sistema', () => {
    expect(queEsElQR('https://citas.casadealabanzasd.com/calendario', 'otro')).toEqual({ tipo: 'PAGINA_PROPIA' })
    expect(queEsElQR('https://casadealabanzasd.com', 'otro')).toEqual({ tipo: 'PAGINA_PROPIA' })
  })

  it('una página de otro sitio dice cuál', () => {
    expect(queEsElQR('https://www.facebook.com/casadealabanza', 'otro')).toEqual({ tipo: 'OTRA_PAGINA', dominio: 'facebook.com' })
    expect(queEsElQR('www.gofundme.com/f/cajita', 'otro')).toEqual({ tipo: 'OTRA_PAGINA', dominio: 'gofundme.com' })
    //  Que se parezca al nombre no basta.
    expect(queEsElQR('https://casadealabanzasd.com.estafa.net', 'otro')).toEqual({ tipo: 'OTRA_PAGINA', dominio: 'casadealabanzasd.com.estafa.net' })
  })

  it('la credencial de un voluntario (sección 48)', () => {
    expect(queEsElQR(`vol${'c3'.repeat(24)}`, 'otro')).toEqual({ tipo: 'VOLUNTARIO' })
  })

  it('cualquier otra cosa', () => {
    expect(queEsElQR('WIFI:S:Iglesia;T:WPA;P:1234;;', 'otro')).toEqual({ tipo: 'TEXTO' })
    expect(queEsElQR('', 'otro')).toEqual({ tipo: 'TEXTO' })
    expect(queEsElQR(null, 'otro')).toEqual({ tipo: 'TEXTO' })
    expect(queEsElQR('https://', 'otro')).toEqual({ tipo: 'TEXTO' })
  })
})

describe('zonaVisible (se lee solo lo que se ve en pantalla)', () => {
  it('camara ancha de computadora: el cuadrado del centro, sin los lados', () => {
    expect(zonaVisible(1280, 720)).toEqual({ x: 280, y: 0, lado: 720 })
  })

  it('camara vertical de telefono: el cuadrado del centro, sin arriba ni abajo', () => {
    expect(zonaVisible(720, 1280)).toEqual({ x: 0, y: 280, lado: 720 })
  })

  it('camara cuadrada: todo', () => {
    expect(zonaVisible(640, 640)).toEqual({ x: 0, y: 0, lado: 640 })
  })

  it('la zona nunca se sale de la imagen', () => {
    for (const [ancho, alto] of [[1920, 1080], [1081, 1920], [333, 500]]) {
      const { x, y, lado } = zonaVisible(ancho, alto)
      expect(x).toBeGreaterThanOrEqual(0)
      expect(y).toBeGreaterThanOrEqual(0)
      expect(x + lado).toBeLessThanOrEqual(ancho)
      expect(y + lado).toBeLessThanOrEqual(alto)
    }
  })
})

describe('entregaDirecta (escanear = entregar, en el caso de todos los días)', () => {
  const HOY = '2026-09-25'
  const cita = (extra = {}) => ({ nombre: 'Ana', codigo_corto: 'CB-1', fecha: HOY, fila: 'carro', estado: 'reservada', ...extra })

  it('una cita de hoy, de mi fila: se entrega al escanear', () => {
    expect(entregaDirecta(cita(), { hoy: HOY, fila: 'carro' })).toBe(true)
    expect(entregaDirecta(cita(), { hoy: HOY, fila: 'ambas' })).toBe(true)
  })

  it('ya entregada o cancelada también va directo: la base contesta "ya recibió" y cuenta el intento', () => {
    expect(entregaDirecta(cita({ estado: 'entregada' }), { hoy: HOY, fila: 'carro' })).toBe(true)
    expect(entregaDirecta(cita({ estado: 'cancelada' }), { hoy: HOY, fila: 'carro' })).toBe(true)
  })

  it('de otro día no: necesita autorización', () => {
    expect(entregaDirecta(cita({ fecha: '2026-09-28' }), { hoy: HOY, fila: 'carro' })).toBe(false)
  })

  it('de la otra fila no: se le dice a dónde ir y el código no se quema', () => {
    expect(entregaDirecta(cita({ fila: 'a_pie' }), { hoy: HOY, fila: 'carro' })).toBe(false)
  })

  it('a pie, escanear también es entregar, llegue antes o después de su turno', () => {
    const aPie = (turno) => cita({ fila: 'a_pie', turno })
    expect(entregaDirecta(aPie(9), { hoy: HOY, fila: 'a_pie' })).toBe(true)
    expect(entregaDirecta(aPie(3), { hoy: HOY, fila: 'a_pie' })).toBe(true)
    //  Pero un código de carros, no: es de la otra fila.
    expect(entregaDirecta(cita({ fila: 'carro' }), { hoy: HOY, fila: 'a_pie' })).toBe(false)
  })

  it('a pie, a quien llegó tarde o con el turno anulado no se le entrega solo (sección 46)', () => {
    const aPie = (extra) => cita({ fila: 'a_pie', turno: 5, ...extra })
    expect(entregaDirecta(aPie({ saltado_en: '2026-09-25T15:05:00' }), { hoy: HOY, fila: 'a_pie' })).toBe(false)
    expect(entregaDirecta(aPie({ anulado: true, estado: 'cancelada' }), { hoy: HOY, fila: 'a_pie' })).toBe(false)
    expect(entregaDirecta(aPie({ saltado_en: null, anulado: false }), { hoy: HOY, fila: 'a_pie' })).toBe(true)
  })

  it('la búsqueda a mano nunca entrega sola (la María equivocada)', () => {
    expect(entregaDirecta(cita({ porCodigo: true }), { hoy: HOY, fila: 'carro' })).toBe(false)
  })

  it('pase vigente sí; pase revocado no', () => {
    expect(entregaDirecta({ pase: true, activo: true, nombre: 'Ana' }, { hoy: HOY, fila: 'carro' })).toBe(true)
    //  El preferente (seccion 50) no se entrega solo: se revisa que sea la persona.
    expect(entregaDirecta({ pase: true, activo: true, preferente: true, nombre: 'Ana' }, { hoy: HOY, fila: 'carro' })).toBe(false)
    expect(entregaDirecta({ pase: true, activo: false, nombre: 'Ana' }, { hoy: HOY, fila: 'carro' })).toBe(false)
  })

  it('código que no existe o sin señal: no', () => {
    expect(entregaDirecta({ resultado: 'NO_EXISTE' }, { hoy: HOY, fila: 'carro' })).toBe(false)
    expect(entregaDirecta({ resultado: 'SIN_CONEXION' }, { hoy: HOY, fila: 'carro' })).toBe(false)
    expect(entregaDirecta(null, { hoy: HOY, fila: 'carro' })).toBe(false)
  })

  it('"Deshacer" se quita antes del minuto que da la base', () => {
    expect(MS_DESHACER_PROPIA).toBeLessThan(60_000)
    expect(MS_DESHACER_PROPIA).toBeGreaterThanOrEqual(30_000)
  })

  it('pasado el minuto, FUERA_DE_PLAZO llega tal cual', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'P0001: FUERA_DE_PLAZO' } })
    await expect(anularEntrega('CB-1', 'Era otro')).rejects.toThrow(/^FUERA_DE_PLAZO$/)
  })
})

describe('los pases en la busqueda del escaner (seccion 61)', () => {
  beforeEach(() => supabase.rpc.mockReset())

  it('con menos de 2 letras ni se pregunta', async () => {
    await expect(pasesParaEscaneo('a')).resolves.toEqual([])
    await expect(pasesParaEscaneo('   ')).resolves.toEqual([])
    await expect(pasesParaEscaneo(null)).resolves.toEqual([])
    expect(supabase.rpc).not.toHaveBeenCalled()
  })

  it('busca por lo escrito', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ codigo_corto: 'CB-1', nombre: 'Rosa' }], error: null })
    await expect(pasesParaEscaneo('Rosa')).resolves.toEqual([{ codigo_corto: 'CB-1', nombre: 'Rosa' }])
    expect(supabase.rpc).toHaveBeenCalledWith('pases_para_escaneo', { p_texto: 'Rosa' })
  })

  it('entregar un pase por su codigo devuelve lo mismo que escanearlo', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ resultado: 'VALIDO_PASE', nombre: 'Rosa' }], error: null })
    await expect(registrarEntregaPasePorCodigo('CB-1')).resolves.toEqual({ resultado: 'VALIDO_PASE', nombre: 'Rosa' })
    expect(supabase.rpc).toHaveBeenCalledWith('registrar_entrega_pase_por_codigo', { p_codigo: 'CB-1' })
  })
})
