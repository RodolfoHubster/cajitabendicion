import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaCarSide, FaPersonWalking } from 'react-icons/fa6'
import { LuCopy, LuKeyRound, LuLayers, LuPlus } from 'react-icons/lu'
import Boton from '../../componentes/Boton'
import CamposApertura from '../../componentes/CamposApertura'
import Campo from '../../componentes/Campo'
import CamposFilaAPie from '../../componentes/CamposFilaAPie'
import CodigoCopiable from '../../componentes/CodigoCopiable'
import DiaEntregaAdmin from '../../componentes/DiaEntregaAdmin'
import InterruptorSuscriptores from '../../componentes/InterruptorSuscriptores'
import PlantillasGuardadas from '../../componentes/PlantillasGuardadas'
import Tarjeta from '../../componentes/Tarjeta'
import {
  accesoSuscriptoresActivo,
  bloquesDelDia,
  calcularAnticipado,
  crearDiaEntrega,
  listarDiasEntrega,
  suscriptoresSinEfecto,
  totalDeLugares,
} from '../../datos/diasEntrega'
import { ahoraSanDiego, sumarDias } from '../../datos/disponibilidad'
import { fechaLarga } from '../../datos/incidencias'
import { hoyLocal } from '../../datos/panel'
import { aplicarPlantilla, fechaBase, plantillaDeDia } from '../../datos/plantilla'
import {
  camposFilaAPie,
  codigoHastaAPie,
  codigoTurnoAPie,
  crearDiaAPie,
  filaAPieParaGuardar,
  guardarFilaAPie,
  prenderCodigoDeCampos,
  problemaFilaAPie,
} from '../../datos/filaAPie'
import { EsqueletoLista } from '../../componentes/Esqueleto'

const ESTILO_SELECT =
  'min-h-14 w-full rounded-xl border border-principal/25 bg-superficie px-3 text-base text-principal shadow-sm outline-none focus:border-principal focus:ring-4 focus:ring-principal/15'

const BOTON_CANCELAR =
  'inline-flex min-h-14 w-full items-center justify-center rounded-xl border border-principal/25 bg-superficie px-4 text-base font-bold text-principal transition hover:border-principal'

const mensajeError = (t, codigo) =>
  t(`diasAdmin.errores.${codigo}`, { defaultValue: t('diasAdmin.errores.ERROR_DESCONOCIDO') })

//  Que filas tiene la fecha: cada una con su icono y su color, como en el escaner.
const OPCIONES_FILAS = [
  { valor: 'carro', Icono: FaCarSide },
  { valor: 'a_pie', Icono: FaPersonWalking },
  { valor: 'ambas', Icono: LuLayers },
]

const BOTON_COPIAR =
  'inline-flex min-h-14 w-full items-center justify-center gap-2 rounded-xl bg-marca px-4 text-center text-base font-bold text-white transition hover:brightness-110 disabled:opacity-60 sm:w-auto'

function NuevoDia({ alCrear, alCancelar, suscriptores }) {
  const { t, i18n } = useTranslation()

  const [fecha, setFecha] = useState('')
  const [horaInicio, setHoraInicio] = useState('14:00')
  const [horaFin, setHoraFin] = useState('18:30')
  const [capacidad, setCapacidad] = useState('20')

  // Cuanta gente cabe con lo que lleva escrito, al vuelo.
  const cabe = totalDeLugares(horaInicio, horaFin, capacidad)
  const [cuando, setCuando] = useState('programar')
  const [abreEn, setAbreEn] = useState('')
  const [conSuscriptores, setConSuscriptores] = useState(false)
  const [anticipo, setAnticipo] = useState('unDia')
  const [abreAnticipadoEn, setAbreAnticipadoEn] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState(null)

  //  Carros, a pie o las dos. La fila a pie va por turnos, sin horarios.
  //  Empieza con las dos (30 de noviembre de 2026): cada entrega tiene las
  //  dos filas, y empezando en "Solo carros" la fila a pie se olvidaba.
  const [filas, setFilas] = useState('ambas')
  const [aPie, setAPie] = useState(() => camposFilaAPie())
  const conCarros = filas !== 'a_pie'
  const conAPie = filas !== 'carro'

  //  "Copiar lo de la fecha anterior" (datos/plantilla.js): las fechas de
  //  las ultimas semanas, para tomar la del mismo dia de la semana.
  const [recientes, setRecientes] = useState([])
  const [plantilla, setPlantilla] = useState(null)
  const [copiando, setCopiando] = useState(false)
  //  null: nada que decir. 'error': no se pudo. Si no, la fecha copiada.
  const [copia, setCopia] = useState(null)
  //  La plantilla guardada que se uso (seccion 61), por su id.
  const [usada, setUsada] = useState(null)
  const base = fechaBase(recientes, fecha)
  const fechaDe = (f) => fechaLarga(f, i18n.language)

  useEffect(() => {
    let vigente = true
    listarDiasEntrega(sumarDias(hoyLocal(), -35))
      .then((dias) => {
        if (vigente) setRecientes(dias)
      })
      .catch(() => {})
    return () => {
      vigente = false
    }
  }, [])

  //  Llena el formulario con una plantilla (la fecha anterior o una guardada).
  function llenar(nueva) {
    const valores = aplicarPlantilla(nueva, fecha)
    setPlantilla(nueva)
    setFilas(valores.filas)
    setHoraInicio(valores.horaInicio)
    setHoraFin(valores.horaFin)
    setCapacidad(valores.capacidad)
    setCuando('programar')
    if (valores.abreEn) setAbreEn(valores.abreEn)
    if (valores.aPie) setAPie(valores.aPie)
  }

  //  Seccion 61: una plantilla guardada, de un toque.
  function usarPlantilla(registro) {
    setError(null)
    setCopia(null)
    llenar(registro.datos)
    setUsada(registro.id)
  }

  async function copiarAnterior() {
    if (!base) return
    setCopiando(true)
    setCopia(null)
    setUsada(null)
    setError(null)
    try {
      const bloques = await bloquesDelDia(base.fecha)
      //  El codigo del dia solo se lee (si se pedia y hasta que hora): la
      //  fecha nueva saca el suyo al crearse.
      const [codigo, hasta] = base.a_pie_bloque_id
        ? await Promise.all([
            codigoTurnoAPie(base.fecha).catch(() => null),
            codigoHastaAPie(base.fecha).catch(() => null),
          ])
        : [null, null]
      llenar(plantillaDeDia(base, bloques ?? [], { codigo, hasta }))
      setCopia(base.fecha)
    } catch {
      setCopia('error')
    }
    setCopiando(false)
  }

  // Al escoger la fecha se propone abrir 3 dias antes a las 12:00 PM (el
  // formulario del lunes se arma el viernes). Se puede cambiar.
  function elegirFecha(valor) {
    setFecha(valor)
    if (!valor) return
    //  Con lo de la fecha anterior, las aperturas caen igual de antes.
    if (plantilla) {
      const valores = aplicarPlantilla(plantilla, valor)
      setAbreEn(valores.abreEn)
      if (valores.aPie) setAPie((antes) => ({ ...antes, otraHora: valores.aPie.otraHora, abreEn: valores.aPie.abreEn }))
      return
    }
    setAbreEn(`${sumarDias(valor, -3)}T12:00`)
  }

  //  Con el registro para suscriptores apagado la casilla no se ve.
  const usarSuscriptores = suscriptores && conSuscriptores

  async function enviar(evento) {
    evento.preventDefault()
    setError(null)

    if (conCarros && cuando !== 'ahora' && suscriptoresSinEfecto(usarSuscriptores, abreEn)) {
      setError('SUSCRIPTORES_FECHA_ABIERTA')
      return
    }

    //  Lo de la fila a pie se revisa antes de crear nada.
    const problema = conAPie ? problemaFilaAPie(fecha, aPie, true) : null
    if (problema) {
      setError('A_PIE_' + problema)
      return
    }

    setEnviando(true)

    //  Solo a pie: la fecha y su fila se crean juntas (todo o nada).
    if (!conCarros) {
      try {
        await crearDiaAPie(filaAPieParaGuardar(fecha, aPie))
      } catch (e) {
        setError(e.message)
        setEnviando(false)
        return
      }
      //  La fecha ya quedo; si el codigo del dia falla (sin senal), se avisa
      //  y se prende dentro del dia. Si sale, se ensena de una vez (seccion 61).
      const codigoDia = await prenderCodigoDeCampos(fecha, aPie).then(
        (codigo) => codigo ?? null,
        () => false,
      )
      alCrear(fecha, '', codigoDia === false ? 'faltoCodigo' : null, codigoDia || null)
      return
    }

    const ahora = cuando === 'ahora'
    const anticipado =
      !ahora && usarSuscriptores ? calcularAnticipado(abreEn, anticipo, abreAnticipadoEn) : null

    try {
      // La base genera el codigo al azar al crear la fecha.
      const codigo = await crearDiaEntrega({
        fecha,
        horaInicio,
        horaFin,
        capacidad: Number(capacidad),
        abreEn: ahora ? ahoraSanDiego() : abreEn,
        abreAnticipadoEn: anticipado,
      })

      //  Las dos filas: la fecha ya quedo; si la fila a pie falla (sin senal),
      //  se avisa y se arma dentro del dia, sin perder la fecha.
      let falto = null
      let codigoDia = null
      if (conAPie) {
        try {
          await guardarFilaAPie(filaAPieParaGuardar(fecha, aPie))
        } catch {
          falto = 'faltoAPie'
        }
        if (!falto) {
          try {
            codigoDia = (await prenderCodigoDeCampos(fecha, aPie)) ?? null
          } catch {
            falto = 'faltoCodigo'
          }
        }
      }
      alCrear(fecha, anticipado ? codigo : '', falto, codigoDia)
    } catch (e) {
      setError(e.message)
      setEnviando(false)
    }
  }

  return (
    <Tarjeta>
      <h2 className="mb-4 text-xl font-bold">{t('diasAdmin.nueva')}</h2>

      <form className="max-w-3xl space-y-4" onSubmit={enviar}>
        <Campo
          etiqueta={t('diasAdmin.fecha')}
          id="nuevaFecha"
          onChange={(e) => elegirFecha(e.target.value)}
          required
          type="date"
          value={fecha}
        />

        {/* Seccion 61: las plantillas guardadas ("Lunes normal"), de un toque. */}
        <PlantillasGuardadas alUsar={usarPlantilla} usada={usada} />

        {/* Lo mismo de cada semana, de un toque (30 de noviembre de 2026):
            el pastor lo capturaba a mano y la fila a pie se le pasaba. */}
        {base && (
          <div className="space-y-3 rounded-xl bg-accion/10 p-4">
            <p className="text-base text-principal">
              {t('diasAdmin.plantilla.texto', { fecha: fechaDe(base.fecha) })}
            </p>
            <button className={BOTON_COPIAR} disabled={copiando} onClick={copiarAnterior} type="button">
              <LuCopy aria-hidden="true" className="h-5 w-5 shrink-0" />
              <span className="min-w-0">
                {copiando ? t('diasAdmin.plantilla.copiando') : t('diasAdmin.plantilla.boton', { fecha: fechaDe(base.fecha) })}
              </span>
            </button>
            {copia === 'error' && (
              <p className="text-base font-semibold text-ya-recibio" role="alert">
                {t('diasAdmin.plantilla.error')}
              </p>
            )}
            {copia && copia !== 'error' && (
              <p className="text-base font-semibold text-puede-pasar" role="status">
                {t('diasAdmin.plantilla.listo', { fecha: fechaDe(copia) })}
              </p>
            )}
          </div>
        )}

        <fieldset>
          <legend className="text-base font-semibold text-principal">{t('diasAdmin.filas.pregunta')}</legend>
          <div className="mt-2 grid gap-2 sm:grid-cols-3">
            {OPCIONES_FILAS.map(({ valor, Icono }) => (
              <label
                className={`flex min-h-14 cursor-pointer items-center gap-3 rounded-xl border-2 px-3 text-base font-semibold text-principal transition ${
                  filas === valor ? 'border-accion bg-accion/15' : 'border-principal/20 hover:border-principal/50'
                }`}
                key={valor}
              >
                <input
                  checked={filas === valor}
                  className="h-5 w-5"
                  name="filasNuevaFecha"
                  onChange={() => {
                    setFilas(valor)
                    setError(null)
                  }}
                  type="radio"
                  value={valor}
                />
                <Icono aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
                <span className="min-w-0">{t(`diasAdmin.filas.${valor}`)}</span>
              </label>
            ))}
          </div>
        </fieldset>

        {conCarros && (
          <section className="space-y-4 border-t border-principal/10 pt-4">
            <h3 className="flex items-center gap-2 text-lg font-bold text-principal">
              <FaCarSide aria-hidden="true" className="h-5 w-5 text-accion" />
              <span className="min-w-0">{t('filas.nombre.carro')}</span>
            </h3>

            <div className="grid grid-cols-2 gap-4 sm:grid-cols-3">
              <Campo
                etiqueta={t('diasAdmin.desde')}
                id="horaInicio"
                onChange={(e) => setHoraInicio(e.target.value)}
                required
                step="900"
                type="time"
                value={horaInicio}
              />
              <Campo
                etiqueta={t('diasAdmin.hasta')}
                id="horaFin"
                onChange={(e) => setHoraFin(e.target.value)}
                required
                step="900"
                type="time"
                value={horaFin}
              />
              <div className="col-span-2 sm:col-span-1">
                <Campo
                  etiqueta={t('diasAdmin.capacidad')}
                  id="capacidad"
                  inputMode="numeric"
                  min="0"
                  onChange={(e) => setCapacidad(e.target.value)}
                  required
                  type="number"
                  value={capacidad}
                />
              </div>
            </div>

            {/* La cuenta completa antes de crear nada: es facil poner 20 en
                cada horario sin caer en que son 380 cajas ese dia. */}
            {cabe && (
              <p className="text-base font-semibold text-principal" role="status">
                {t('diasAdmin.cabenEnTotal', cabe)}
              </p>
            )}

            <label className="flex flex-col gap-2" htmlFor="cuandoAbre">
              <span className="text-base font-semibold text-principal">{t('diasAdmin.cuandoAbre')}</span>
              <select
                className={ESTILO_SELECT}
                id="cuandoAbre"
                onChange={(e) => setCuando(e.target.value)}
                value={cuando}
              >
                <option value="programar">{t('diasAdmin.abreProgramado')}</option>
                <option value="ahora">{t('diasAdmin.abreAhora')}</option>
              </select>
            </label>

            {/* A la vista desde el principio, con o sin fecha: al escoger
                la fecha se propone la apertura sola. */}
            {cuando === 'programar' && (
              <CamposApertura
                abreAnticipadoEn={abreAnticipadoEn}
                abreEn={abreEn}
                alCambiarAbreAnticipadoEn={setAbreAnticipadoEn}
                alCambiarAbreEn={setAbreEn}
                alCambiarAnticipo={setAnticipo}
                alCambiarConSuscriptores={setConSuscriptores}
                anticipo={anticipo}
                conAcceso={suscriptores}
                conSuscriptores={conSuscriptores}
                id="nueva"
              />
            )}
          </section>
        )}

        {/* La fila a pie va por turnos: hora de inicio, cuantos turnos y
            cuando se abren (una hora antes, lo recomendado). */}
        {conAPie && (
          <section className="space-y-3 rounded-xl border-2 border-accion/50 p-4">
            <h3 className="flex items-center gap-2 text-lg font-bold text-principal">
              <FaPersonWalking aria-hidden="true" className="h-5 w-5 text-accion" />
              <span className="min-w-0">{t('filaAPieAdmin.titulo')}</span>
            </h3>
            <CamposFilaAPie alCambiar={setAPie} conCodigo fecha={fecha} id="nueva" valor={aPie} />
          </section>
        )}

        {error && (
          <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
            {mensajeError(t, error)}
          </p>
        )}

        <div className="grid gap-2 sm:grid-cols-2">
          <Boton disabled={enviando} type="submit">
            {enviando ? t('diasAdmin.creando') : t('diasAdmin.crear')}
          </Boton>
          <button className={BOTON_CANCELAR} onClick={alCancelar} type="button">
            {t('diasAdmin.cancelar')}
          </button>
        </div>
      </form>
    </Tarjeta>
  )
}

/**
 * Horarios y cupos: las fechas de entrega, cuando se abren sus registros,
 * el acceso de suscriptores y los lugares de cada horario.
 *
 * La lista muestra un renglon por fecha; al tocarla se abre con todo
 * editable. La primera se abre sola para que se vea que se puede editar.
 */
export default function HorariosAdmin() {
  const { t } = useTranslation()

  const [dias, setDias] = useState(null)
  const [error, setError] = useState(null)
  const [recarga, setRecarga] = useState(0)
  const [creando, setCreando] = useState(false)
  // undefined: todavia no se decide cual abrir. null: todas plegadas a mano.
  const [abierta, setAbierta] = useState(undefined)
  // null: nada que avisar. '': se creo sin suscriptores. Texto: su codigo.
  const [creada, setCreada] = useState(null)
  // Se creo, pero algo de la fila a pie no se pudo guardar: 'faltoAPie'
  // (la fila) o 'faltoCodigo' (el codigo del dia). null: nada.
  const [falto, setFalto] = useState(null)
  //  El codigo del dia de la fila a pie, si se pidio (seccion 61).
  const [codigoDia, setCodigoDia] = useState(null)

  //  El registro para suscriptores de Facebook, prendido o apagado (seccion
  //  60). null: todavia no se sabe, o no se pudo leer; mientras, cada fecha
  //  ensena su casilla como antes.
  const [suscriptores, setSuscriptores] = useState(null)
  const [errorSuscriptores, setErrorSuscriptores] = useState(null)
  const conSuscriptores = suscriptores !== false

  const recargar = () => setRecarga((n) => n + 1)

  useEffect(() => {
    let vigente = true

    accesoSuscriptoresActivo()
      .then((activo) => {
        if (vigente) setSuscriptores(activo)
      })
      .catch((e) => {
        if (vigente) setErrorSuscriptores(e.message)
      })

    return () => {
      vigente = false
    }
  }, [])

  //  Al apagarlo, las fechas que vienen pierden su acceso anticipado: se
  //  vuelven a leer para que ya no lo ensenen.
  function alCambiarSuscriptores(activo) {
    setSuscriptores(activo)
    setErrorSuscriptores(null)
    recargar()
  }

  useEffect(() => {
    let vigente = true

    listarDiasEntrega()
      .then((resultado) => {
        if (!vigente) return
        setDias(resultado)
        setError(null)
        //  Al entrar no se abre ninguna: se ve la lista y se escoge.
        setAbierta((actual) => (actual === undefined ? null : actual))
      })
      .catch((e) => {
        if (vigente) setError(e.message)
      })

    return () => {
      vigente = false
    }
  }, [recarga])

  function alCrear(fecha, codigo, queFalto = null, codigoDelDia = null) {
    setCreando(false)
    setCreada(codigo)
    setFalto(queFalto)
    setCodigoDia(codigoDelDia)
    setAbierta(fecha)
    recargar()
  }

  return (
    <div className="space-y-4">
      <Tarjeta>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h1 className="text-2xl font-bold">{t('diasAdmin.titulo')}</h1>
            <p className="text-base text-principal/70">{t('diasAdmin.ayuda')}</p>
          </div>
          {!creando && (
            <Boton
              className="sm:w-auto sm:px-6"
              onClick={() => {
                setCreada(null)
                setCreando(true)
              }}
            >
              <LuPlus aria-hidden="true" className="h-5 w-5" />
              <span className="min-w-0">{t('diasAdmin.nueva')}</span>
            </Boton>
          )}
        </div>

        {creada !== null && (
          <div className="mt-3 space-y-2 rounded-xl bg-puede-pasar/10 p-3" role="status">
            <p className="text-base font-semibold text-puede-pasar">
              {creada ? t('diasAdmin.creadaConCodigo') : t('diasAdmin.creada')}
            </p>
            {creada && <CodigoCopiable autoCopiar codigo={creada} />}
            {/* Seccion 61: el codigo del dia, a la vista desde que se crea. */}
            {codigoDia && (
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl border-2 border-dashed border-accion bg-accion/10 px-3 py-2">
                <span className="inline-flex items-center gap-2 text-base font-semibold text-principal">
                  <LuKeyRound aria-hidden="true" className="h-5 w-5 text-accion" />
                  <span className="min-w-0">{t('diasAdmin.codigoDelDiaCreado')}</span>
                </span>
                <span className="font-titulo text-4xl font-bold tracking-[0.3em] text-principal">{codigoDia}</span>
              </div>
            )}
            {codigoDia && <p className="text-base text-principal/80">{t('diasAdmin.codigoDelDiaCartel')}</p>}
            {falto && (
              <p className="rounded-xl bg-accion/15 p-3 text-base text-principal" role="alert">
                {t(`diasAdmin.filas.${falto}`)}
              </p>
            )}
          </div>
        )}
      </Tarjeta>

      {creando && (
        <NuevoDia alCancelar={() => setCreando(false)} alCrear={alCrear} suscriptores={conSuscriptores} />
      )}

      {/* Sin tarjeta alrededor (30 de noviembre de 2026): cada fecha ya es
          su tarjeta, y una dentro de otra dejaba poco espacio en el celular. */}
      <section className="space-y-3">
        <h2 className="px-1 text-xl font-bold">{t('diasAdmin.lista')}</h2>

        {error && (
          <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
            {mensajeError(t, error)}
          </p>
        )}
        {!error && dias === null && <EsqueletoLista texto={t('diasAdmin.cargando')} />}
        {dias && dias.length === 0 && <p className="text-base">{t('diasAdmin.sinDias')}</p>}

        {dias && dias.length > 0 && (
          <ul className="space-y-3">
            {dias.map((dia) => (
              <DiaEntregaAdmin
                abierta={abierta === dia.fecha}
                alAlternar={() => setAbierta((actual) => (actual === dia.fecha ? null : dia.fecha))}
                alCambiar={recargar}
                dia={dia}
                key={dia.fecha}
                suscriptores={conSuscriptores}
              />
            ))}
          </ul>
        )}
      </section>

      {/* Al final: el pastor lo apago y casi nunca se mueve. */}
      <InterruptorSuscriptores
        activo={suscriptores}
        alCambiar={alCambiarSuscriptores}
        errorAlLeer={errorSuscriptores}
      />
    </div>
  )
}
