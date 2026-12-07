import { useTranslation } from 'react-i18next'
import { FaFacebook, FaInstagram, FaPaypal, FaTiktok } from 'react-icons/fa6'
import { LuClock, LuGlobe, LuMapPin, LuPhone } from 'react-icons/lu'
import { SiGofundme } from 'react-icons/si'
import { Link, useLocation } from 'react-router-dom'
import { ORGANIZACION } from '../datos/organizacion'
import { anchoPagina } from '../rutas/anchoPagina'
import BotonInstalar from './BotonInstalar'
import BotonTema from './BotonTema'
import SelectorLetra from './SelectorLetra'
import { LogoIglesia } from './Logo'

const EXTERNO = { rel: 'noopener noreferrer', target: '_blank' }

export default function Pie() {
  const { t } = useTranslation()
  const { pathname } = useLocation()

  // Dentro del panel el pie completo solo estorba: el voluntario necesita la
  // pantalla para escanear, no los horarios de la iglesia.
  const enPanel = pathname.startsWith('/admin') || pathname.startsWith('/escanear')

  if (enPanel) {
    return (
      <footer
        className={`mx-auto flex w-full ${anchoPagina(pathname)} flex-wrap items-center justify-center gap-x-6 gap-y-2 px-4 pb-8 pt-2`}
      >
        <Link
          className="inline-flex min-h-14 items-center text-base text-principal/70 underline underline-offset-4 hover:text-principal"
          to="/"
        >
          {t('navegacion.verSitio')}
        </Link>
        {/* Tambien en el panel: el que escanea al anochecer lo agradece. */}
        <SelectorLetra variante="borde" />
        <BotonTema variante="borde" />
        <BotonInstalar variante="borde" />
      </footer>
    )
  }

  // Agrupadas por cuenta: hay dos Facebook y dos TikTok, y un icono solo no
  // dice de quien es. Un enlace vacio no se muestra.
  const grupos = [
    {
      nombre: ORGANIZACION.programa,
      redes: [
        { href: ORGANIZACION.redes.facebookDespensa, etiqueta: t('pie.redes.facebookDespensa'), Icono: FaFacebook },
        { href: ORGANIZACION.redes.tiktokCajita, etiqueta: t('pie.redes.tiktokCajita'), Icono: FaTiktok },
      ],
    },
    {
      nombre: ORGANIZACION.iglesia,
      redes: [
        { href: ORGANIZACION.redes.facebookIglesia, etiqueta: t('pie.redes.facebookIglesia'), Icono: FaFacebook },
        { href: ORGANIZACION.redes.instagramIglesia, etiqueta: t('pie.redes.instagramIglesia'), Icono: FaInstagram },
        { href: ORGANIZACION.redes.tiktokIglesia, etiqueta: t('pie.redes.tiktokIglesia'), Icono: FaTiktok },
      ],
    },
  ]
    .map((grupo) => ({ ...grupo, redes: grupo.redes.filter((red) => red.href) }))
    .filter((grupo) => grupo.redes.length > 0)

  const apoyos = [
    { href: ORGANIZACION.apoyo.paypal, texto: t('donar.paypal'), Icono: FaPaypal },
    { href: ORGANIZACION.apoyo.gofundme, texto: t('donar.gofundme'), Icono: SiGofundme },
    { href: ORGANIZACION.apoyo.suscripcionFacebook, texto: t('donar.suscribirse'), Icono: FaFacebook },
  ].filter((apoyo) => apoyo.href)

  const enlaceClaro =
    'inline-flex min-h-14 items-center gap-2 rounded-xl bg-white/10 px-4 text-base font-semibold text-white transition hover:bg-white/20 focus-visible:outline-none focus-visible:ring-4 focus-visible:ring-accion/60'

  return (
    <footer className="mt-10 bg-marca text-white">
      {/* grid-cols-1: la columna nunca es mas ancha que la pantalla. Con la
          letra grande del telefono, el nombre de la iglesia baja debajo del logo. */}
      <div className="mx-auto grid w-full max-w-3xl grid-cols-1 gap-10 px-4 py-10 sm:grid-cols-2">
        <section className="min-w-0">
          <div className="flex flex-wrap items-center gap-3">
            <LogoIglesia className="h-16 w-auto shrink-0" />
            <div className="min-w-0">
              <p className="text-base text-white/70">{t('pie.bienvenidos')}</p>
              <p className="font-titulo text-xl font-bold leading-tight">{ORGANIZACION.iglesia}</p>
              <p className="text-base text-accion">{t('pie.comunidad')}</p>
            </div>
          </div>

          <ul className="mt-6 space-y-5 text-base">
            <li className="flex gap-3">
              <LuMapPin aria-hidden="true" className="mt-1 h-5 w-5 shrink-0 text-accion" />
              <div>
                <p>{ORGANIZACION.direccion}</p>
                <div className="mt-2 flex flex-wrap gap-2">
                  <a className={enlaceClaro} href={ORGANIZACION.mapas.google} {...EXTERNO}>
                    Google Maps
                  </a>
                  <a className={enlaceClaro} href={ORGANIZACION.mapas.apple} {...EXTERNO}>
                    Apple Maps
                  </a>
                </div>
              </div>
            </li>

            {/* Son los servicios de la iglesia, no la entrega de despensas:
                se rotula para que nadie llegue el domingo por su caja. */}
            <li className="flex gap-3">
              <LuClock aria-hidden="true" className="mt-1 h-5 w-5 shrink-0 text-accion" />
              <div>
                <p className="font-semibold">{t('pie.servicios')}</p>
                <p className="text-white/85">{t('pie.horarioServicios')}</p>
              </div>
            </li>

            <li className="flex items-center gap-3">
              <LuPhone aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
              <a
                className="inline-flex min-h-14 items-center font-semibold underline-offset-4 hover:underline"
                href={ORGANIZACION.telefonoEnlace}
              >
                {/* En un renglon: con la letra grande salia "(619) 734-" y "5886". */}
                <span className="whitespace-nowrap">{ORGANIZACION.telefono}</span>
              </a>
            </li>

            <li className="flex items-center gap-3">
              <LuGlobe aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
              <a
                className="inline-flex min-h-14 items-center font-semibold underline-offset-4 hover:underline"
                href={ORGANIZACION.sitioIglesia}
                {...EXTERNO}
              >
                {t('pie.sitioIglesia')}
              </a>
            </li>
          </ul>
        </section>

        <section>
          {grupos.length > 0 && (
            <>
              <h2 className="font-titulo text-lg font-bold">{t('pie.siguenos')}</h2>
              <div className="mt-3 space-y-4">
                {grupos.map(({ nombre, redes }) => (
                  <div key={nombre}>
                    <p className="text-base text-white/80">{nombre}</p>
                    <ul className="mt-2 flex flex-wrap gap-3">
                      {redes.map(({ href, etiqueta, Icono }) => (
                        <li key={href}>
                          <a
                            aria-label={etiqueta}
                            className="flex h-14 w-14 items-center justify-center rounded-full bg-white/10 transition hover:bg-accion hover:text-sobre-accion focus-visible:outline-none focus-visible:ring-4 focus-visible:ring-accion/60"
                            href={href}
                            title={etiqueta}
                            {...EXTERNO}
                          >
                            <Icono aria-hidden="true" className="h-6 w-6" />
                          </a>
                        </li>
                      ))}
                    </ul>
                  </div>
                ))}
              </div>
            </>
          )}

          <h2 className="mt-8 font-titulo text-lg font-bold">{t('pie.apoya')}</h2>
          <p className="mt-1 text-base text-white/80">{t('donar.aclaracion')}</p>
          <ul className="mt-3 flex flex-col gap-2">
            {apoyos.map(({ href, texto, Icono }) => (
              <li key={href}>
                <a className={`${enlaceClaro} w-full`} href={href} {...EXTERNO}>
                  <Icono aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
                  <span className="min-w-0">{texto}</span>
                </a>
              </li>
            ))}
          </ul>
        </section>
      </div>

      {/* Para leer mejor: el tamano de la letra y el modo oscuro, juntos. */}
      <div className="border-t border-white/10">
        <div className="mx-auto flex w-full max-w-3xl flex-wrap items-center justify-center gap-x-8 gap-y-3 px-4 py-4">
          <SelectorLetra />
          <BotonTema />
          <BotonInstalar variante="claro" />
        </div>
      </div>

      <div className="border-t border-white/10">
        <div className="mx-auto flex w-full max-w-3xl flex-col items-center justify-between gap-2 px-4 py-3 text-base text-white/70 sm:flex-row">
          <p>
            © {new Date().getFullYear()} {ORGANIZACION.iglesia}
          </p>
          <div className="flex flex-wrap items-center justify-center gap-x-6">
            <Link
              className="inline-flex min-h-14 items-center underline underline-offset-4 hover:text-white"
              to="/privacidad"
            >
              {t('navegacion.privacidad')}
            </Link>
            <Link
              className="inline-flex min-h-14 items-center underline underline-offset-4 hover:text-white"
              to="/admin/login"
            >
              {t('navegacion.accesoPersonal')}
            </Link>
          </div>
        </div>
      </div>
    </footer>
  )
}
