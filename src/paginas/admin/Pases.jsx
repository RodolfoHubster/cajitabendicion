import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaWheelchair } from 'react-icons/fa6'
import {
  LuChevronDown,
  LuCrown,
  LuPackageCheck,
  LuPlus,
  LuQrCode,
  LuRefreshCw,
  LuRotateCcw,
  LuStar,
  LuTrash2,
  LuUserPlus,
} from 'react-icons/lu'
import { Link, useOutletContext } from 'react-router-dom'
import AvisoMismoNombre from '../../componentes/AvisoMismoNombre'
import Boton from '../../componentes/Boton'
import Campo from '../../componentes/Campo'
import CasillaVip from '../../componentes/CasillaVip'
import Desplegable from '../../componentes/Desplegable'
import { EsqueletoLista } from '../../componentes/Esqueleto'
import FormPasePreferente from '../../componentes/FormPasePreferente'
import Paginacion from '../../componentes/Paginacion'
import { BORDE_ORO, FONDO_ORO } from '../../componentes/SelloVip'
import Tarjeta from '../../componentes/Tarjeta'
import VentanaPase from '../../componentes/VentanaPase'
import { normalizarCodigoCorto, pareceCodigoCorto } from '../../datos/codigoCorto'
import { aFechaLocal } from '../../datos/disponibilidad'
import { fechasDeEntrega } from '../../datos/fechasEntrega'
import { paginar } from '../../datos/filtros'
import { hoyLocal } from '../../datos/panel'
import {
  FILTROS_PASES,
  borrarPase,
  buscarPases,
  contarPases,
  crearPase,
  diasParaMarcar,
  filtrarPases,
  listarPases,
  marcarEntregaPase,
  marcarPasePreferente,
  marcarPaseVip,
  pasesConMismoNombre,
  renovarPase,
  revocarPase,
} from '../../datos/pases'
import RegistrarPersona from './RegistrarPersona'

//  Los botones de "Opciones": grandes, para el dedo.
const BOTON_OPCION =
  'inline-flex min-h-12 items-center gap-2 rounded-xl border border-principal/30 bg-superficie px-3 text-base font-semibold text-principal transition hover:border-principal disabled:opacity-60'

//  Seccion 53: cuantos se ven por pagina (de arranque, 10).
const TAMANOS_PASES = [10, 25, 50, 100]

/**
 * Los pases permanentes: verlos, renovarles el codigo, quitarlos y
 * volver a darlos.
 *
 * Es el permiso mas delicado del sistema, por eso las acciones que cambian
 * algo preguntan antes: renovar deja sin servir el codigo que la persona ya
 * trae, y quitar le cierra la puerta.
 *
 * Dar un pase pregunta primero "¿Ya tiene codigo CB?": si si, se escribe;
 * si no, se registra aqui mismo (los datos de Registrar persona, sin fecha
 * ni horario). En los dos caminos, la casilla VIP en dorado. El pase sirve
 * en la fila de carros y en la de a pie.
 *
 * Seccion 53: filtros (comunes, VIP, preferentes, quitados), 10 por pagina
 * de arranque, y el administrador marca a mano la caja de un pase que no se
 * escaneo, escogiendo el dia de entrega.
 *
 * Seccion 61 (4 de diciembre de 2026): cada pase en un renglon limpio
 * (nombre, VIP o preferente, codigo y cajas) y todo lo demas en
 * "Opciones", con sus preguntas ahi mismo. De los quitados, el
 * administrador los puede "Borrar de la lista". Antes de dar un pase se
 * avisa si otra persona con el mismo nombre ya tiene uno. Quien solo tiene
 * la palomita de pases preferentes ve solo ese formulario.
 */
export default function Pases() {
  const { t, i18n } = useTranslation()
  //  Lo VIP solo lo pone o lo quita el administrador (la base lo revisa).
  const { rol, permisos = [] } = useOutletContext() ?? {}
  const esAdmin = rol === 'admin'
  //  Sin "dar pases", solo el pase preferente (seccion 61).
  const puedeDarPases = esAdmin || permisos.includes('dar_pases')
  //  Quien no sabe el codigo CB lo busca por nombre en Personas.
  const puedeBuscarPersonas = esAdmin || permisos.includes('ver_personas')
  //  Registrarla aqui mismo pide la palomita de registrar personas.
  const puedeRegistrar = esAdmin || permisos.includes('registrar_personas')
  //  "¿Ya tiene codigo CB?": null sin contestar, 'si' o 'no'.
  const [tieneCodigo, setTieneCodigo] = useState(null)
  const camino = puedeRegistrar ? tieneCodigo : 'si'

  //  Dar un pase a alguien que ya esta registrado, por su codigo CB.
  const [nuevo, setNuevo] = useState({ codigo: '', motivo: '', vip: false })
  const [intentoNuevo, setIntentoNuevo] = useState(false)
  //  { codigo, pases }: otros pases con el mismo nombre (seccion 61).
  const [mismoNombre, setMismoNombre] = useState(null)

  const [pases, setPases] = useState(null)
  //  Arriba: lo de la lista y lo de dar un pase. errorFila: dentro de Opciones.
  const [error, setError] = useState(null)
  const [errorFila, setErrorFila] = useState(null)
  const [busqueda, setBusqueda] = useState('')

  //  El codigo CB con las Opciones abiertas (uno a la vez).
  const [abierto, setAbierto] = useState(null)
  // El codigo CB sobre el que se esta preguntando algo, y que se pregunta.
  const [confirmando, setConfirmando] = useState(null)
  const [motivo, setMotivo] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const [aviso, setAviso] = useState(null)
  // El QR se ve en una ventana del panel, no en otra pagina.
  const [verPase, setVerPase] = useState(null)
  //  El formulario del pase preferente (seccion 50), abierto o no.
  const [preferenteAbierto, setPreferenteAbierto] = useState(() => !puedeDarPases)
  //  { codigo, nota } mientras se escribe la nota de un pase de la lista.
  const [notaDe, setNotaDe] = useState(null)
  //  Seccion 53.
  const [filtro, setFiltro] = useState('todos')
  const [pagina, setPagina] = useState(1)
  const [porPagina, setPorPagina] = useState(TAMANOS_PASES[0])
  //  { codigo, nombre, fecha, fila, motivo } mientras se marca su entrega.
  const [entregaDe, setEntregaDe] = useState(null)
  const [dias, setDias] = useState(null)
  const hoy = hoyLocal()

  // Se vuelve a pedir la lista despues de cada cambio.
  const [recarga, setRecarga] = useState(0)

  useEffect(() => {
    //  La lista pide "dar pases": con solo preferentes ni se pregunta.
    if (!puedeDarPases) return undefined
    let vigente = true

    listarPases()
      .then((lista) => {
        if (!vigente) return
        setPases(lista)
        setError(null)
      })
      .catch((e) => {
        if (vigente) setError(e.message)
      })

    return () => {
      vigente = false
    }
  }, [recarga, puedeDarPases])

  const fecha = (dia) =>
    dia
      ? new Intl.DateTimeFormat(i18n.language, { day: 'numeric', month: 'short', year: 'numeric' }).format(
          aFechaLocal(dia),
        )
      : '—'

  const mensajeError = (codigo) => t(`citas.errores.${codigo}`, { defaultValue: t('citas.errores.ERROR_DESCONOCIDO') })

  //  El aviso sale arriba de la lista: que se vea sin buscarlo.
  function avisar(nuevoAviso) {
    setAviso(nuevoAviso)
    requestAnimationFrame(() =>
      document.getElementById('aviso-pases')?.scrollIntoView?.({ behavior: 'smooth', block: 'center' }),
    )
  }

  function cerrarPreguntas() {
    setConfirmando(null)
    setNotaDe(null)
    setEntregaDe(null)
    setErrorFila(null)
  }

  function alternar(codigo) {
    setAbierto((actual) => (actual === codigo ? null : codigo))
    cerrarPreguntas()
  }

  //  Despues de cambiar algo de un pase: se cierran sus Opciones y sale el aviso.
  function listo(nuevoAviso) {
    cerrarPreguntas()
    setAbierto(null)
    avisar(nuevoAviso)
    setRecarga((n) => n + 1)
  }

  function preguntar(codigo, accion) {
    cerrarPreguntas()
    setConfirmando({ codigo, accion })
    setMotivo('')
    setAviso(null)
  }

  async function confirmar() {
    const { codigo, accion } = confirmando
    setOcupado(true)
    setErrorFila(null)

    try {
      if (accion === 'renovar') {
        const pase = await renovarPase(codigo)
        listo({ codigo, texto: t('pases.renovado'), token: pase?.token })
      } else if (accion === 'revocar') {
        await revocarPase(codigo, motivo)
        listo({ codigo, texto: t('pases.quitado') })
      } else if (accion === 'borrar') {
        //  Si ya recibio cajas solo se esconde: sus cajas siguen en los reportes.
        const resultado = await borrarPase(codigo)
        listo({ codigo, texto: t(resultado === 'OCULTO' ? 'pases.borrar.oculto' : 'pases.borrar.borrado', { codigo }) })
      } else {
        const pase = await crearPase(codigo, motivo)
        listo({ codigo, texto: t('pases.devuelto'), token: pase?.token })
      }
    } catch (e) {
      setErrorFila(e.message)
    } finally {
      setOcupado(false)
    }
  }

  const codigoValido = pareceCodigoCorto(nuevo.codigo)
  const codigoNuevo = codigoValido ? normalizarCodigoCorto(nuevo.codigo) : null
  const avisadoNombre = mismoNombre && mismoNombre.codigo === codigoNuevo ? mismoNombre.pases : null

  async function darPase(evento) {
    evento.preventDefault()
    setIntentoNuevo(true)
    setError(null)
    setAviso(null)
    if (!codigoValido) return

    const codigo = codigoNuevo
    setOcupado(true)
    try {
      //  Seccion 61: si otra persona con ese nombre ya tiene pase, primero
      //  se ensena; el segundo toque lo da. Si no se pudo preguntar, se da.
      if (!avisadoNombre) {
        const iguales = await pasesConMismoNombre({ codigo }).catch(() => [])
        if (iguales.length > 0) {
          setMismoNombre({ codigo, pases: iguales })
          return
        }
      }

      const pase = await crearPase(codigo, nuevo.motivo, { vip: esAdmin && nuevo.vip })
      avisar({
        codigo,
        texto: nuevo.vip && esAdmin ? t('pases.dadoVip', { codigo }) : t('pases.dado', { codigo }),
        token: pase?.token,
      })
      setNuevo({ codigo: '', motivo: '', vip: false })
      setIntentoNuevo(false)
      setMismoNombre(null)
      setRecarga((n) => n + 1)
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  //  Se registro aqui mismo y ya tiene su pase.
  function alRegistrarConPase({ codigo, token, vip }) {
    setError(null)
    avisar({
      codigo,
      texto: vip ? t('pases.dadoVip', { codigo }) : t('pases.dado', { codigo }),
      token,
    })
    setTieneCodigo(null)
    setRecarga((n) => n + 1)
  }

  function alDarPreferente(pase) {
    setError(null)
    setPreferenteAbierto(!puedeDarPases)
    avisar({
      codigo: pase.codigo_corto,
      texto: t('pases.preferente.dado', { codigo: pase.codigo_corto }),
      token: pase.token,
    })
    setRecarga((n) => n + 1)
  }

  async function cambiarVip(pase) {
    setErrorFila(null)
    setOcupado(true)
    try {
      await marcarPaseVip(pase.codigo_corto, !pase.vip)
      listo({
        codigo: pase.codigo_corto,
        texto: t(pase.vip ? 'pases.vipQuitado' : 'pases.vipPuesto', { codigo: pase.codigo_corto }),
      })
    } catch (e) {
      setErrorFila(e.message)
    } finally {
      setOcupado(false)
    }
  }

  //  Volverlo preferente (con su nota) o quitarselo.
  async function guardarPreferente(codigo, hacer, nota = null) {
    setErrorFila(null)
    setOcupado(true)
    try {
      await marcarPasePreferente(codigo, hacer, nota)
      listo({ codigo, texto: t(hacer ? 'pases.preferente.puesto' : 'pases.preferente.quitado', { codigo }) })
    } catch (e) {
      setErrorFila(e.message)
    } finally {
      setOcupado(false)
    }
  }

  //  La caja de un pase que no se escaneo (seccion 53): los dias se piden al abrir.
  async function abrirEntrega(pase) {
    cerrarPreguntas()
    setAviso(null)
    let lista = dias
    if (!lista) {
      try {
        lista = diasParaMarcar(await fechasDeEntrega(), hoy)
        setDias(lista)
      } catch (e) {
        setErrorFila(e.message)
        return
      }
    }
    setEntregaDe({ codigo: pase.codigo_corto, nombre: pase.nombre, fecha: lista[0] ?? '', fila: 'carro', motivo: '' })
  }

  async function marcarEntrega() {
    setOcupado(true)
    setErrorFila(null)
    try {
      await marcarEntregaPase(entregaDe.codigo, entregaDe)
      listo({
        codigo: entregaDe.codigo,
        texto: t('pases.entrega.lista', { nombre: entregaDe.nombre, dia: fecha(entregaDe.fecha) }),
      })
    } catch (e) {
      setErrorFila(e.message)
    } finally {
      setOcupado(false)
    }
  }

  const cuentas = contarPases(pases)
  const filtrados = buscarPases(filtrarPases(pases, filtro), busqueda)
  const paginados = paginar(filtrados, pagina, porPagina)

  const activos = (pases ?? []).filter((pase) => pase.activo).length
  const vips = (pases ?? []).filter((pase) => pase.activo && pase.vip).length
  const preferentes = (pases ?? []).filter((pase) => pase.activo && pase.preferente).length

  //  ¿Renovar, quitar, devolver o borrar? Dentro de las Opciones de ese pase.
  const preguntaConfirmar = () => (
    <div
      aria-labelledby="pregunta-pase"
      className="aparecer rounded-xl border border-principal/25 bg-superficie p-4"
      role="alertdialog"
    >
      <p className="flex items-start gap-2 text-base font-semibold text-principal" id="pregunta-pase">
        {confirmando.accion === 'renovar' ? (
          <LuRefreshCw aria-hidden="true" className="mt-1 h-5 w-5 shrink-0" />
        ) : confirmando.accion === 'devolver' ? (
          <LuRotateCcw aria-hidden="true" className="mt-1 h-5 w-5 shrink-0" />
        ) : (
          <LuTrash2 aria-hidden="true" className="mt-1 h-5 w-5 shrink-0" />
        )}
        <span className="min-w-0">{t(`pases.pregunta.${confirmando.accion}`, { codigo: confirmando.codigo })}</span>
      </p>

      {(confirmando.accion === 'revocar' || confirmando.accion === 'devolver') && (
        <div className="mt-3">
          <Campo
            etiqueta={t('pases.motivo')}
            id="motivo-pase"
            onChange={(e) => setMotivo(e.target.value)}
            type="text"
            value={motivo}
          />
        </div>
      )}

      <div className="mt-3 grid gap-2 sm:grid-cols-2">
        <Boton disabled={ocupado} onClick={confirmar}>
          {ocupado ? t('pases.guardando') : t(`pases.si.${confirmando.accion}`)}
        </Boton>
        <Boton onClick={() => setConfirmando(null)} variant="secondary">
          {t('pases.no')}
        </Boton>
      </div>
    </div>
  )

  //  La caja de un pase que no se escaneo (seccion 53).
  const preguntaEntrega = () => (
    <div
      aria-labelledby="entrega-pase"
      className="aparecer space-y-3 rounded-xl border-2 border-accion bg-accion/10 p-4"
      role="dialog"
    >
      <p className="flex items-center gap-2 text-base font-semibold text-principal" id="entrega-pase">
        <LuPackageCheck aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('pases.entrega.titulo', { nombre: entregaDe.nombre, codigo: entregaDe.codigo })}</span>
      </p>
      <p className="text-base text-principal/80">{t('pases.entrega.ayuda')}</p>
      {dias && dias.length === 0 ? (
        <p className="text-base font-semibold text-ya-recibio">{t('pases.entrega.sinDias')}</p>
      ) : (
        <label className="flex flex-col gap-1 text-base font-semibold text-principal" htmlFor="entrega-dia">
          {t('pases.entrega.dia')}
          <select
            className="min-h-14 rounded-xl border border-principal/25 bg-superficie px-3 text-base text-principal outline-none focus:border-principal"
            id="entrega-dia"
            onChange={(e) => setEntregaDe({ ...entregaDe, fecha: e.target.value })}
            value={entregaDe.fecha}
          >
            {(dias ?? []).map((dia) => (
              <option key={dia} value={dia}>
                {dia === hoy ? t('pases.entrega.hoyEs', { dia: fecha(dia) }) : fecha(dia)}
              </option>
            ))}
          </select>
        </label>
      )}
      <fieldset>
        <legend className="mb-1 text-base font-semibold text-principal">{t('pases.entrega.fila')}</legend>
        <div className="grid gap-2 sm:grid-cols-2">
          {['carro', 'a_pie'].map((valor) => (
            <label
              className={`flex min-h-12 cursor-pointer items-center gap-3 rounded-xl border px-4 ${
                entregaDe.fila === valor ? 'border-2 border-principal bg-superficie' : 'border-principal/25 bg-superficie'
              }`}
              key={valor}
            >
              <input
                checked={entregaDe.fila === valor}
                className="h-5 w-5 shrink-0 accent-principal"
                name="entrega-fila"
                onChange={() => setEntregaDe({ ...entregaDe, fila: valor })}
                type="radio"
                value={valor}
              />
              <span className="text-base font-semibold text-principal">{t(`pases.entrega.filas.${valor}`)}</span>
            </label>
          ))}
        </div>
      </fieldset>
      <Campo
        etiqueta={t('pases.entrega.motivo')}
        id="entrega-motivo"
        maxLength={200}
        onChange={(e) => setEntregaDe({ ...entregaDe, motivo: e.target.value })}
        placeholder={t('pases.entrega.motivoEjemplo')}
        value={entregaDe.motivo}
      />
      <div className="grid gap-2 sm:grid-cols-2">
        <Boton disabled={ocupado || !entregaDe.fecha} onClick={marcarEntrega}>
          {ocupado ? t('pases.guardando') : t('pases.entrega.si')}
        </Boton>
        <Boton onClick={() => setEntregaDe(null)} variant="secondary">
          {t('pases.no')}
        </Boton>
      </div>
    </div>
  )

  //  Volverlo preferente, o cambiar su nota (seccion 50).
  const preguntaNota = () => (
    <div
      aria-labelledby="nota-pase"
      className="aparecer space-y-3 rounded-xl border border-principal/25 bg-superficie p-4"
      role="dialog"
    >
      <p className="flex items-center gap-2 text-base font-semibold text-principal" id="nota-pase">
        <FaWheelchair aria-hidden="true" className="h-5 w-5 shrink-0" />
        <span className="min-w-0">{t('pases.preferente.notaDe', { codigo: notaDe.codigo })}</span>
      </p>
      <Campo
        etiqueta={t('pases.preferente.nota')}
        id="nota-de-pase"
        maxLength={200}
        onChange={(e) => setNotaDe({ ...notaDe, nota: e.target.value })}
        placeholder={t('pases.preferente.notaEjemplo')}
        value={notaDe.nota}
      />
      <div className="grid gap-2 sm:grid-cols-2">
        <Boton disabled={ocupado} onClick={() => guardarPreferente(notaDe.codigo, true, notaDe.nota)}>
          {ocupado ? t('pases.guardando') : t('pases.preferente.guardar')}
        </Boton>
        <Boton onClick={() => setNotaDe(null)} variant="secondary">
          {t('pases.no')}
        </Boton>
      </div>
    </div>
  )

  return (
    <Tarjeta>
      <h1 className="mb-1 flex items-center gap-2 text-2xl font-bold">
        <LuStar aria-hidden="true" className="h-6 w-6 text-accion" />
        <span className="min-w-0">{t('pases.titulo')}</span>
      </h1>
      {puedeDarPases && <p className="mb-4 text-base text-principal/70">{t('pases.ayuda')}</p>}

      {/* Dar el pase: con su codigo CB, o registrandola aqui mismo. */}
      {puedeDarPases && (
        <section className="mb-6 space-y-3 rounded-2xl border border-principal/20 p-4">
          <h2 className="text-lg font-bold text-principal">{t('pases.dar')}</h2>

          {puedeRegistrar && (
            <fieldset>
              <legend className="mb-2 text-base font-semibold text-principal">{t('pases.tieneCodigo')}</legend>
              <div className="grid gap-2 sm:grid-cols-2">
                {['si', 'no'].map((valor) => (
                  <label
                    className={`flex min-h-14 cursor-pointer items-center gap-3 rounded-xl border px-4 ${
                      tieneCodigo === valor ? 'border-2 border-principal bg-principal/5' : 'border-principal/25'
                    }`}
                    key={valor}
                  >
                    <input
                      checked={tieneCodigo === valor}
                      className="h-5 w-5 shrink-0 accent-principal"
                      name="tiene-codigo"
                      onChange={() => setTieneCodigo(valor)}
                      type="radio"
                      value={valor}
                    />
                    <span className="text-base font-semibold text-principal">{t(`pases.tieneCodigoOpciones.${valor}`)}</span>
                  </label>
                ))}
              </div>
            </fieldset>
          )}

          {camino === 'no' && (
            <div className="aparecer rounded-xl bg-principal/5 p-3">
              <p className="mb-3 flex items-center gap-2 text-base font-semibold text-principal">
                <LuUserPlus aria-hidden="true" className="h-5 w-5 text-accion" />
                <span className="min-w-0">{t('pases.registrarAqui')}</span>
              </p>
              <RegistrarPersona alTerminar={alRegistrarConPase} modo="pase" />
            </div>
          )}

          {camino === 'si' && (
            <form className="aparecer space-y-3" noValidate onSubmit={darPase}>
              <div className="grid gap-3 sm:grid-cols-2">
                <Campo
                  autoCapitalize="characters"
                  error={intentoNuevo && !codigoValido ? t('pases.faltaCodigo') : undefined}
                  etiqueta={t('pases.codigoPersona')}
                  id="pase-codigo"
                  onChange={(e) => setNuevo({ ...nuevo, codigo: e.target.value })}
                  placeholder="CB-4871"
                  value={nuevo.codigo}
                />
                <Campo
                  etiqueta={t('pases.motivoOpcional')}
                  id="pase-motivo"
                  onChange={(e) => setNuevo({ ...nuevo, motivo: e.target.value })}
                  value={nuevo.motivo}
                />
              </div>

              {puedeBuscarPersonas && (
                <p className="text-base">
                  <Link className="font-semibold text-principal underline underline-offset-4" to="/admin/personas">
                    {t('pases.buscarEnPersonas')}
                  </Link>
                </p>
              )}

              {/* Lo VIP, enmarcado en dorado para que no pase desapercibido. */}
              {esAdmin && (
                <CasillaVip alCambiar={(vip) => setNuevo({ ...nuevo, vip })} id="pase-vip" marcada={nuevo.vip} />
              )}

              <AvisoMismoNombre pases={avisadoNombre} />

              <Boton className="sm:w-auto sm:px-6" disabled={ocupado} type="submit">
                <LuPlus aria-hidden="true" className="h-5 w-5" />
                <span className="min-w-0">
                  {ocupado ? t('pases.guardando') : avisadoNombre ? t('pases.mismoNombre.darIgual') : t('pases.darBoton')}
                </span>
              </Boton>
            </form>
          )}
        </section>
      )}

      {/* Seccion 50: tercera edad o movilidad reducida. Solo su nombre y una
          nota para reconocerla; pasa sin fila y se revisa al escanear. */}
      <section className="mb-6 space-y-3 rounded-2xl border-2 border-principal/30 p-4">
        <h2 className="flex items-center gap-2 text-lg font-bold text-principal">
          <FaWheelchair aria-hidden="true" className="h-5 w-5" />
          <span className="min-w-0">{t('pases.preferente.titulo')}</span>
        </h2>
        <p className="text-base text-principal/80">{t('pases.preferente.ayuda')}</p>

        {preferenteAbierto ? (
          <FormPasePreferente alCancelar={() => setPreferenteAbierto(false)} alTerminar={alDarPreferente} />
        ) : (
          <button
            className="inline-flex min-h-12 items-center gap-2 rounded-xl border border-principal/30 bg-superficie px-4 text-base font-semibold text-principal"
            onClick={() => setPreferenteAbierto(true)}
            type="button"
          >
            <LuPlus aria-hidden="true" className="h-5 w-5 text-accion" />
            <span className="min-w-0">{t('pases.preferente.abrir')}</span>
          </button>
        )}
      </section>

      {error && (
        <p className="mb-4 rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
          {mensajeError(error)}
        </p>
      )}

      {aviso && (
        <div className="mb-4 scroll-mt-24 rounded-xl bg-puede-pasar/10 p-3 text-base text-principal" id="aviso-pases" role="status">
          <p className="font-semibold">{aviso.texto}</p>
          {aviso.token && (
            <button
              className="mt-1 min-h-12 font-semibold text-principal underline underline-offset-4"
              onClick={() => setVerPase(aviso.token)}
              type="button"
            >
              {t('pases.verQR')}
            </button>
          )}
        </div>
      )}

      {!puedeDarPases ? null : pases === null ? (
        <EsqueletoLista texto={t('pases.cargando')} />
      ) : pases.length === 0 ? (
        <p className="text-base">{t('pases.sinPases')}</p>
      ) : (
        <>
          <div className="mb-3 sm:max-w-sm">
            <Campo
              autoComplete="off"
              etiqueta={t('pases.buscar')}
              id="buscar-pase"
              onChange={(e) => {
                setBusqueda(e.target.value)
                setPagina(1)
                setAbierto(null)
              }}
              placeholder={t('filtros.buscarEjemplo')}
              type="search"
              value={busqueda}
            />
          </div>

          {/* Seccion 53: de un toque, solo los de un tipo. */}
          <div aria-label={t('pases.filtros.titulo')} className="mb-3 flex flex-wrap gap-2" role="group">
            {FILTROS_PASES.map((clave) => {
              const activo = filtro === clave
              return (
                <button
                  aria-pressed={activo}
                  className={`inline-flex min-h-12 items-center gap-1.5 rounded-full border-2 px-4 text-base font-semibold transition ${
                    activo ? 'border-marca bg-marca text-white' : 'border-principal/20 bg-superficie text-principal hover:border-principal'
                  }`}
                  key={clave}
                  onClick={() => {
                    setFiltro(clave)
                    setPagina(1)
                    setAbierto(null)
                  }}
                  type="button"
                >
                  {clave === 'vip' && <LuCrown aria-hidden="true" className="h-4 w-4" />}
                  {clave === 'preferentes' && <FaWheelchair aria-hidden="true" className="h-4 w-4" />}
                  {t(`pases.filtros.${clave}`, { count: cuentas[clave] })}
                </button>
              )
            })}
          </div>

          <p className="mb-1 text-base text-principal/70">
            {t('pases.activos', { count: activos })}
            {vips > 0 && ` · ${t('pases.vips', { count: vips })}`}
            {preferentes > 0 && ` · ${t('pases.preferente.cuantos', { count: preferentes })}`}
          </p>

          {/* Seccion 61: un renglon limpio por pase; lo demas, en "Opciones". */}
          <ul className="divide-y divide-principal/10 border-y border-principal/10">
            {paginados.filas.map((pase) => {
              const abiertoAqui = abierto === pase.codigo_corto
              const idOpciones = `opciones-${pase.codigo_corto}`

              return (
                <li key={pase.codigo_corto}>
                  <div className="flex items-center gap-3 py-3">
                    <div className="min-w-0 flex-1">
                      <p className="flex flex-wrap items-center gap-x-2 gap-y-1">
                        <span
                          className={`text-lg font-semibold ${pase.activo ? 'text-principal' : 'text-principal/70 line-through'}`}
                        >
                          {pase.nombre}
                        </span>
                        {pase.vip && (
                          <span
                            className={`inline-flex items-center gap-1 rounded-full border ${BORDE_ORO} ${FONDO_ORO} px-2 text-chica font-bold text-principal`}
                          >
                            <LuCrown aria-hidden="true" className="h-3.5 w-3.5 text-[#B8860B]" />
                            VIP
                          </span>
                        )}
                        {pase.preferente && (
                          <span className="inline-flex items-center gap-1 rounded-full border border-principal px-2 text-chica font-bold text-principal">
                            <FaWheelchair aria-hidden="true" className="h-3.5 w-3.5" />
                            <span className="min-w-0">{t('preferente.etiqueta')}</span>
                          </span>
                        )}
                        {!pase.activo && (
                          <span className="rounded-full bg-ya-recibio/10 px-2 text-chica font-bold text-ya-recibio">
                            {t('pases.opciones.quitado')}
                          </span>
                        )}
                      </p>
                      <p className="flex flex-wrap items-center gap-x-2 text-base text-principal/70">
                        <span className="font-titulo font-bold tracking-wide text-principal">{pase.codigo_corto}</span>
                        <span>· {t('personas.cajas', { count: pase.cajas_entregadas ?? 0 })}</span>
                        {pase.activo && pase.ultima_entrega === hoy && (
                          <span className="flex w-fit items-center gap-1 rounded-full bg-puede-pasar/15 px-2 text-chica font-semibold text-puede-pasar">
                            <LuPackageCheck aria-hidden="true" className="h-3.5 w-3.5" />
                            <span className="min-w-0">{t('pases.entrega.hoy')}</span>
                          </span>
                        )}
                      </p>
                    </div>
                    <button
                      aria-controls={idOpciones}
                      aria-expanded={abiertoAqui}
                      className="inline-flex min-h-12 shrink-0 items-center gap-1 rounded-xl border border-principal/30 px-3 text-base font-semibold text-principal transition hover:border-principal"
                      onClick={() => alternar(pase.codigo_corto)}
                      type="button"
                    >
                      <span className="min-w-0">{t('pases.opciones.boton')}</span>
                      <LuChevronDown
                        aria-hidden="true"
                        className={`girar-suave h-5 w-5 shrink-0 ${abiertoAqui ? 'rotate-180' : ''}`}
                      />
                    </button>
                  </div>

                  <Desplegable abierto={abiertoAqui} id={idOpciones}>
                    <div className="mb-3 space-y-3 rounded-xl bg-principal/5 p-3">
                      <div className="space-y-0.5 text-base text-principal/80">
                        {pase.nota && <p>{t('pases.preferente.notaEnLista', { nota: pase.nota })}</p>}
                        {pase.motivo && <p>{t('pases.opciones.motivo', { motivo: pase.motivo })}</p>}
                        <p>{t('pases.opciones.ultima', { fecha: fecha(pase.ultima_entrega) })}</p>
                        {!pase.activo && (
                          <p>
                            {t('pases.quitadoEl', { cuando: fecha(pase.revocado_en?.slice(0, 10)) })}
                            {pase.motivo_revocacion && ` · ${pase.motivo_revocacion}`}
                          </p>
                        )}
                      </div>

                      <div className="flex flex-wrap gap-2">
                        {pase.activo ? (
                          <>
                            <button className={BOTON_OPCION} onClick={() => setVerPase(pase.token)} type="button">
                              <LuQrCode aria-hidden="true" className="h-5 w-5 shrink-0" />
                              <span className="min-w-0">{t('pases.verQR')}</span>
                            </button>
                            {esAdmin && (
                              <button className={BOTON_OPCION} onClick={() => abrirEntrega(pase)} type="button">
                                <LuPackageCheck aria-hidden="true" className="h-5 w-5 shrink-0" />
                                <span className="min-w-0">{t('pases.entrega.boton')}</span>
                              </button>
                            )}
                            {esAdmin && (
                              <button
                                className={BOTON_OPCION}
                                disabled={ocupado}
                                onClick={() => cambiarVip(pase)}
                                type="button"
                              >
                                <LuCrown aria-hidden="true" className="h-5 w-5 shrink-0 text-[#B8860B]" />
                                <span className="min-w-0">{pase.vip ? t('pases.quitarVip') : t('pases.hacerVip')}</span>
                              </button>
                            )}
                            <button
                              className={BOTON_OPCION}
                              onClick={() => {
                                cerrarPreguntas()
                                setNotaDe({ codigo: pase.codigo_corto, nota: pase.nota ?? '' })
                              }}
                              type="button"
                            >
                              <FaWheelchair aria-hidden="true" className="h-5 w-5 shrink-0" />
                              <span className="min-w-0">
                                {pase.preferente ? t('pases.preferente.editarNota') : t('pases.preferente.hacer')}
                              </span>
                            </button>
                            {pase.preferente && (
                              <button
                                className={BOTON_OPCION}
                                disabled={ocupado}
                                onClick={() => guardarPreferente(pase.codigo_corto, false)}
                                type="button"
                              >
                                <span className="min-w-0">{t('pases.preferente.quitar')}</span>
                              </button>
                            )}
                            <button
                              className={BOTON_OPCION}
                              onClick={() => preguntar(pase.codigo_corto, 'renovar')}
                              type="button"
                            >
                              <LuRefreshCw aria-hidden="true" className="h-5 w-5 shrink-0" />
                              <span className="min-w-0">{t('pases.renovar')}</span>
                            </button>
                            <button
                              className={`${BOTON_OPCION} text-ya-recibio`}
                              onClick={() => preguntar(pase.codigo_corto, 'revocar')}
                              type="button"
                            >
                              <LuTrash2 aria-hidden="true" className="h-5 w-5 shrink-0" />
                              <span className="min-w-0">{t('pases.quitar')}</span>
                            </button>
                          </>
                        ) : (
                          <>
                            <button
                              className={BOTON_OPCION}
                              onClick={() => preguntar(pase.codigo_corto, 'devolver')}
                              type="button"
                            >
                              <LuRotateCcw aria-hidden="true" className="h-5 w-5 shrink-0" />
                              <span className="min-w-0">{t('pases.devolver')}</span>
                            </button>
                            {esAdmin && (
                              <button
                                className={`${BOTON_OPCION} text-ya-recibio`}
                                onClick={() => preguntar(pase.codigo_corto, 'borrar')}
                                type="button"
                              >
                                <LuTrash2 aria-hidden="true" className="h-5 w-5 shrink-0" />
                                <span className="min-w-0">{t('pases.borrar.boton')}</span>
                              </button>
                            )}
                          </>
                        )}
                      </div>

                      {abiertoAqui && confirmando?.codigo === pase.codigo_corto && preguntaConfirmar()}
                      {abiertoAqui && entregaDe?.codigo === pase.codigo_corto && preguntaEntrega()}
                      {abiertoAqui && notaDe?.codigo === pase.codigo_corto && preguntaNota()}

                      {abiertoAqui && errorFila && (
                        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
                          {mensajeError(errorFila)}
                        </p>
                      )}
                    </div>
                  </Desplegable>
                </li>
              )
            })}
          </ul>

          {filtrados.length === 0 ? (
            <p className="mt-3 text-base">{t('filtros.sinResultados')}</p>
          ) : (
            <Paginacion
              alCambiarPagina={(n) => {
                setPagina(n)
                setAbierto(null)
              }}
              alCambiarPorPagina={(n) => {
                setPorPagina(n)
                setPagina(1)
                setAbierto(null)
              }}
              id="pases"
              porPagina={porPagina}
              resultado={paginados}
              tamanos={TAMANOS_PASES}
              totalSinFiltro={pases.length}
            />
          )}
        </>
      )}

      {verPase && <VentanaPase alCerrar={() => setVerPase(null)} token={verPase} />}
    </Tarjeta>
  )
}
