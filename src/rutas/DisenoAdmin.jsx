import { useCallback, useEffect, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuChevronDown, LuCircleHelp, LuMenu } from 'react-icons/lu'
import { NavLink, Outlet, useLocation, useNavigate, useOutletContext } from 'react-router-dom'
import BotonInstalar from '../componentes/BotonInstalar'
import GuiaDelPanel from '../componentes/guia/GuiaDelPanel'
import {
  EVENTO_ABRIR_GUIA,
  VERSION_GUIA,
  guiaDeRol,
  marcarGuiaVista,
  pasosDeGuia,
  pasosDeSeccion,
  pasosPendientes,
  versionVista,
} from '../datos/guia'
import { cerrarSesion } from '../datos/sesion'
import { menuPorGrupos, seccionActual, seccionesVisibles } from './menu'

export default function DisenoAdmin() {
  const { t } = useTranslation()
  const navegar = useNavigate()
  const { pathname } = useLocation()
  const contexto = useOutletContext()
  const { rol, correo, permisos } = contexto

  // En movil el menu empieza cerrado: deslizar una fila de diez pestanas
  // para llegar a la ultima era lentisimo con el telefono en una mano.
  const [abierto, setAbierto] = useState(false)

  const secciones = seccionesVisibles(rol, permisos)
  const actual = seccionActual(secciones, pathname)

  //  En pantalla grande el menu se desliza solo (21 de noviembre de 2026):
  //  la pantalla de la derecha ya no se alarga hasta donde acaba el menu. Si
  //  se entra directo a una seccion de las de abajo, que se vea marcada.
  const menu = useRef(null)
  useEffect(() => {
    const caja = menu.current
    const marcado = caja?.querySelector('a[aria-current="page"]')
    if (!caja || !marcado || caja.scrollHeight <= caja.clientHeight) return
    const limites = caja.getBoundingClientRect()
    const enlace = marcado.getBoundingClientRect()
    if (enlace.top < limites.top) caja.scrollTop -= limites.top - enlace.top + 8
    else if (enlace.bottom > limites.bottom) caja.scrollTop += enlace.bottom - limites.bottom + 8
  }, [pathname])
  //  Agrupado: el dia de la entrega, personas y pases, preparar, numeros,
  //  administracion. Con un solo grupo (el voluntario) no hace falta titulo.
  const grupos = menuPorGrupos(secciones)

  // La guia paso a paso: { pasos, novedades } mientras esta abierta.
  const [guia, setGuia] = useState(null)
  const tipoGuia = guiaDeRol(rol)

  //  La primera vez que esta cuenta entra al panel (o si hay novedades desde
  //  la ultima vez), la guia se abre sola. Se guarda por cuenta: en un
  //  telefono compartido, el segundo voluntario tambien la ve.
  useEffect(() => {
    let vigente = true

    versionVista(tipoGuia, correo).then((vista) => {
      if (!vigente || vista >= VERSION_GUIA) return
      const claves = seccionesVisibles(rol, permisos).map((seccion) => seccion.clave)
      const pendientes = pasosPendientes(pasosDeGuia({ rol, permisos, secciones: claves }), vista)
      //  Si lo nuevo es de pantallas que no le tocan, no hay nada que ensenarle.
      if (pendientes.length > 0) setGuia({ pasos: pendientes, novedades: vista > 0 })
      else marcarGuiaVista(tipoGuia, correo)
    })

    return () => {
      vigente = false
    }
  }, [tipoGuia, correo, rol, permisos])

  //  Terminada, saltada o cerrada: ya la vio. Se vuelve a abrir desde el menu.
  const cerrarGuia = useCallback(() => {
    setGuia(null)
    marcarGuiaVista(tipoGuia, correo)
  }, [tipoGuia, correo])

  //  La "Ayuda" del encabezado abre esta guia: dentro del panel no lleva a
  //  las preguntas del publico (16 de octubre de 2026: sacaba del panel).
  //  Desde el 17 de noviembre de 2026 abre primero los pasos de la pantalla
  //  en la que se esta (en el escaner, los del escaner): quien pide ayuda a
  //  media entrega no tiene que pasar los veinte pasos. La completa, a un toque.
  useEffect(() => {
    const abrir = () => {
      setAbierto(false)
      const visibles = seccionesVisibles(rol, permisos)
      const todos = pasosDeGuia({ rol, permisos, secciones: visibles.map((seccion) => seccion.clave) })
      const deEsta = pasosDeSeccion(todos, seccionActual(visibles, pathname)?.clave)
      setGuia({ pasos: deEsta, novedades: false, completa: deEsta.length < todos.length ? todos : null })
    }
    globalThis.addEventListener?.(EVENTO_ABRIR_GUIA, abrir)
    return () => globalThis.removeEventListener?.(EVENTO_ABRIR_GUIA, abrir)
  }, [rol, permisos, pathname])

  //  De los pasos de esta pantalla a la guia completa, desde su primer paso.
  function verGuiaCompleta() {
    setGuia((abierta) => (abierta?.completa ? { pasos: abierta.completa, novedades: false } : abierta))
  }

  function abrirGuia() {
    setAbierto(false)
    const claves = secciones.map((seccion) => seccion.clave)
    setGuia({ pasos: pasosDeGuia({ rol, permisos, secciones: claves }), novedades: false })
  }

  async function salir() {
    await cerrarSesion()
    navegar('/admin/login', { replace: true })
  }

  const estilo = ({ isActive }) =>
    [
      'flex min-h-14 items-center whitespace-nowrap rounded-xl px-4 text-base font-semibold transition',
      isActive ? 'bg-marca text-white' : 'text-principal hover:bg-principal/10',
    ].join(' ')

  const cuenta = (
    <>
      <p className="break-all text-base text-principal/70">{correo}</p>
      <p className="text-base font-semibold text-principal">{t(`rol.nombre.${rol}`)}</p>
      <button
        className="mt-2 min-h-14 w-full rounded-xl border border-principal text-base font-semibold text-principal"
        onClick={salir}
        type="button"
      >
        {t('admin.salir')}
      </button>
    </>
  )

  return (
    <div className="flex flex-col gap-4 lg:flex-row lg:items-start">
      {/*
        En movil, un boton que abre la lista completa de una vez. En
        pantalla grande, la misma lista siempre a la vista, a un lado.
      */}
      {/*
        En pantalla grande, con su propio deslizador: con el raton encima se
        mueve solo el menu (y al llegar al final no arrastra la pagina); sobre
        la derecha, solo la pantalla. Lo de arriba (6rem) es lo que mide el
        encabezado, mas la franja de pruebas si la hay.
      */}
      <nav
        className="menu-panel lg:sticky lg:top-[calc(var(--alto-aviso-pruebas,0px)_+_6rem)] lg:-mx-1 lg:max-h-[calc(100dvh_-_var(--alto-aviso-pruebas,0px)_-_7rem)] lg:w-64 lg:shrink-0 lg:overflow-y-auto lg:overscroll-contain lg:px-1 lg:pb-1"
        ref={menu}
      >
        <button
          aria-controls="menu-panel"
          aria-expanded={abierto}
          className="flex min-h-14 w-full items-center justify-between gap-3 rounded-xl border border-principal/25 bg-superficie px-4 text-base font-semibold text-principal shadow-sm lg:hidden"
          onClick={() => setAbierto((estaba) => !estaba)}
          type="button"
        >
          <span className="flex min-w-0 items-center gap-3">
            <LuMenu aria-hidden="true" className="h-6 w-6 shrink-0" />
            {/* El nombre de donde se esta: el boton dice algo, no solo tres rayas. */}
            {/* Entero, aunque baje de renglon con la letra grande: "Registrar pers…" no se entiende. */}
            <span className="min-w-0 text-left leading-tight">{actual ? t(`nav.${actual.clave}`) : t('nav.menu')}</span>
          </span>
          <LuChevronDown
            aria-hidden="true"
            className={`h-6 w-6 shrink-0 transition-transform ${abierto ? 'rotate-180' : ''}`}
          />
        </button>

        <div
          className={`${
            abierto ? 'mt-2' : 'hidden'
          } space-y-3 rounded-xl border border-principal/15 bg-superficie p-2 shadow-lg lg:mt-0 lg:block lg:space-y-4 lg:border-0 lg:bg-transparent lg:p-0 lg:shadow-none`}
          id="menu-panel"
        >
          {grupos.map(({ grupo, secciones: delGrupo }) => (
            <section aria-labelledby={grupos.length > 1 ? `menu-grupo-${grupo}` : undefined} key={grupo}>
              {grupos.length > 1 && (
                <h2
                  className="px-4 pb-1 text-chica font-bold uppercase tracking-wide text-principal/70"
                  id={`menu-grupo-${grupo}`}
                >
                  {t(`nav.grupos.${grupo}`)}
                </h2>
              )}
              <ul className="space-y-1">
                {delGrupo.map(({ a, clave, exacta }) => (
                  <li key={a}>
                    {/* Se cierra al escoger: en movil, si no, tapa la pantalla. */}
                    <NavLink className={estilo} end={exacta} onClick={() => setAbierto(false)} to={a}>
                      {t(`nav.${clave}`)}
                    </NavLink>
                  </li>
                ))}
              </ul>
            </section>
          ))}

          {/* La guia paso a paso, para volver a verla cuando se quiera (en cualquier telefono). */}
          <button
            className="flex min-h-14 w-full items-center gap-2 whitespace-nowrap rounded-xl px-4 text-left text-base font-semibold text-principal transition hover:bg-principal/10"
            onClick={abrirGuia}
            type="button"
          >
            <LuCircleHelp aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
            <span className="min-w-0">{t('guia.abrir')}</span>
          </button>

          {/* Solo en Android: el panel como app en la pantalla de inicio. */}
          <BotonInstalar alInstalar={() => setAbierto(false)} variante="menu" />
        </div>

        <div className="mt-3 hidden rounded-xl bg-principal/5 p-3 lg:block">{cuenta}</div>
      </nav>

      <div className="min-w-0 flex-1">
        {/* Cada pantalla entra con un movimiento corto; el menu se queda quieto. */}
        <div className="entrar-pagina" key={pathname}>
          <Outlet context={contexto} />
        </div>

        <div className="mt-4 rounded-xl bg-principal/5 p-3 lg:hidden print:hidden">{cuenta}</div>
      </div>

      {guia && (
        <GuiaDelPanel
          alCerrar={cerrarGuia}
          alVerTodo={guia.completa ? verGuiaCompleta : null}
          // Con key: al pasar a la guia completa empieza desde su primer paso.
          key={guia.completa ? 'pantalla' : 'completa'}
          novedades={guia.novedades}
          pasos={guia.pasos}
        />
      )}
    </div>
  )
}
