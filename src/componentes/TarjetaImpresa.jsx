import { useTranslation } from 'react-i18next'
import { ORGANIZACION } from '../datos/organizacion'
import { horaImpresa } from '../datos/tarjetas'

/**
 * Una tarjeta para imprimir, enmicar y recortar (seccion 66): el formato de
 * las tarjetitas del pastor, con los colores de Cajita (azul y naranja; el
 * amarillo de antes era el papel). Mide 3.5 x 2.2 pulgadas (8.9 x 5.6 cm):
 * caben 8 en una hoja carta con margen.
 *
 * No lleva nombre: el QR es solo el token (como el de un pase) y abajo el
 * codigo T- por si no se deja leer. Es papel: va blanco en cualquier modo, y
 * los colores van fijos, no del tema.
 *
 *   fastpass  fondo azul, boleto naranja "FASTPASS"
 *   cita      fondo blanco, la hora impresa (solo de referencia)
 *
 * qr: la imagen SVG ya dibujada (qrDeTarjeta).
 */

const AZUL = '#1B3A6B'
const NARANJA = '#F5A03C'

//  El techo del logo, de lado a lado arriba de la tarjeta.
function Techo() {
  return (
    <svg aria-hidden="true" className="absolute inset-x-0 top-[2pt] h-[0.27in] w-full" preserveAspectRatio="none" viewBox="0 0 370 40">
      <path d="M-5 38 185 4l190 34" fill="none" stroke={NARANJA} strokeLinecap="round" strokeLinejoin="round" strokeWidth="3.4" />
      <path d="M84 22V9h13v9" fill="none" stroke={NARANJA} strokeLinejoin="round" strokeWidth="3.4" />
    </svg>
  )
}

//  Una cajita abierta con corazon, muy tenue, de fondo.
function CajaDeFondo({ color }) {
  return (
    <svg aria-hidden="true" className="absolute bottom-[0.3in] right-[1.1in] w-[1.3in]" viewBox="0 0 120 100">
      <g fill="none" stroke={color} strokeLinejoin="round" strokeWidth="4">
        <path d="M10 38 60 22l50 16v46L60 98 10 84z" />
        <path d="M10 38l50 16 50-16M60 54v44" />
        <path d="M10 38 0 22l50-14 10 14M110 38l10-16-50-14-10 14" />
      </g>
      <path d="M26 66c0-5 6-7 9-2 3-5 9-3 9 2 0 6-9 12-9 12s-9-6-9-12z" fill={color} />
    </svg>
  )
}

function Reloj() {
  return (
    <svg aria-hidden="true" className="h-[22pt] w-[22pt] shrink-0" viewBox="0 0 40 40">
      <circle cx="21" cy="23" fill="none" r="12.5" stroke={AZUL} strokeWidth="3.2" />
      <rect fill={AZUL} height="4" rx="1.5" width="8" x="17" y="4" />
      <path d="M21 23v-8M21 23l6 4M1 18h6M0 24h6M2 30h6" stroke={AZUL} strokeLinecap="round" strokeWidth="2.8" />
    </svg>
  )
}

function Calendario() {
  return (
    <svg aria-hidden="true" className="h-[20pt] w-[20pt] shrink-0" viewBox="0 0 30 30">
      <rect fill="#fff" height="22" rx="3" stroke={AZUL} strokeWidth="2.2" width="25" x="2.5" y="5" />
      <path d="M2.5 5h25v6h-25z" fill={NARANJA} />
      <path d="M9 2.5v5M21 2.5v5" stroke={AZUL} strokeLinecap="round" strokeWidth="2.4" />
      <g fill={AZUL}>
        {[0, 1, 2, 3].flatMap((c) =>
          [0, 1, 2].map((r) => <rect height="2.6" key={`${c}-${r}`} rx=".5" width="2.8" x={6.2 + c * 5} y={13.8 + r * 4.2} />),
        )}
      </g>
    </svg>
  )
}

function CuadroQR({ qr, codigo, alt }) {
  return (
    <div className="flex shrink-0 flex-col items-center rounded-[7pt] border-[1.5pt] bg-white px-[5pt] pb-[2pt] pt-[5pt]" style={{ borderColor: NARANJA }}>
      {/* SVG: sale nitido al imprimir, a cualquier tamano. */}
      <img alt={alt} className="h-[0.95in] w-[0.95in]" src={qr} />
      <p className="font-titulo text-[13pt] font-bold leading-tight tracking-wide" style={{ color: AZUL }}>
        {codigo}
      </p>
    </div>
  )
}

export default function TarjetaImpresa({ tarjeta, qr }) {
  const { t } = useTranslation()
  const alt = t('tarjetas.impresa.qrAlt', { codigo: tarjeta.codigo })

  if (tarjeta.tipo === 'fastpass') {
    return (
      <div
        className="relative flex h-[2.2in] w-[3.5in] break-inside-avoid flex-col overflow-hidden rounded-[8pt]"
        style={{ background: AZUL }}
      >
        <Techo />
        <CajaDeFondo color="rgba(255,255,255,.07)" />
        <div className="relative flex flex-1 items-center gap-[6pt] pb-[4pt] pl-[9pt] pr-[8pt] pt-[0.24in]">
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-[5pt]">
              <img
                alt=""
                className="h-[0.52in] w-[0.52in] shrink-0 rounded-full border-[1.5pt] bg-white"
                src={ORGANIZACION.logos.cajita}
                style={{ borderColor: NARANJA }}
              />
              <div className="font-titulo font-extrabold uppercase leading-[0.95] text-[#fff]">
                <p className="text-[17pt]">{t('tarjetas.impresa.cajita')}</p>
                <p className="text-[6.5pt]" style={{ color: NARANJA }}>
                  {t('tarjetas.impresa.de')}
                </p>
                <p className="text-[13.5pt]">{t('tarjetas.impresa.bendicion')}</p>
              </div>
            </div>
            <p className="mb-[5pt] mt-[3pt] text-[5pt] font-semibold uppercase tracking-wide text-[#cfd9ea]">
              {t('tarjetas.impresa.lema')}
            </p>
            <div
              className="flex items-center gap-[5pt] rounded-[6pt] px-[8pt] py-[3pt]"
              style={{
                background: NARANJA,
                clipPath: 'polygon(0 0,100% 0,100% 36%,95% 50%,100% 64%,100% 100%,0 100%,0 64%,5% 50%,0 36%)',
              }}
            >
              <Reloj />
              <div style={{ color: AZUL }}>
                <p className="font-titulo text-[16pt] font-extrabold italic leading-none">FASTPASS</p>
                <p className="mt-[1pt] text-[5pt] font-bold uppercase tracking-wide">{t('tarjetas.impresa.acceso')}</p>
              </div>
            </div>
          </div>
          <CuadroQR alt={alt} codigo={tarjeta.codigo} qr={qr} />
        </div>
        <div className="relative flex h-[0.4in] items-center gap-[5pt] px-[9pt]" style={{ background: NARANJA, color: AZUL }}>
          <svg aria-hidden="true" className="h-[12pt] w-[12pt] shrink-0" viewBox="0 0 24 24">
            <path d="M12 2.5a6.5 6.5 0 0 0-6.5 6.5c0 5 6.5 12.5 6.5 12.5S18.5 14 18.5 9A6.5 6.5 0 0 0 12 2.5z" fill={AZUL} />
            <circle cx="12" cy="9" fill={NARANJA} r="2.4" />
          </svg>
          <div className="min-w-0 leading-tight">
            <p className="font-titulo text-[8.5pt] font-extrabold uppercase">{t('tarjetas.impresa.calle')}</p>
            <p className="text-[5.5pt] font-semibold uppercase tracking-[0.15em]">{t('tarjetas.impresa.ciudad')}</p>
          </div>
          <p className="ml-auto text-right font-titulo text-[6.5pt] italic leading-tight">{t('tarjetas.impresa.juntos')}</p>
        </div>
      </div>
    )
  }

  const hora = horaImpresa(tarjeta.hora)
  return (
    <div
      className="relative flex h-[2.2in] w-[3.5in] break-inside-avoid flex-col overflow-hidden rounded-[8pt] border-[1.5pt] bg-white"
      style={{ borderColor: AZUL, color: AZUL }}
    >
      <Techo />
      <CajaDeFondo color="rgba(27,58,107,.06)" />
      <div className="relative flex flex-1 items-center gap-[6pt] pb-[3pt] pl-[9pt] pr-[7pt] pt-[0.22in]">
        <div className="flex min-w-0 flex-1 flex-col gap-[4pt]">
          <div className="flex items-center gap-[5pt] border-b-[1pt] pb-[4pt]" style={{ borderColor: NARANJA }}>
            <img alt="" className="h-[0.44in] w-[0.44in] shrink-0 rounded-full" src={ORGANIZACION.logos.cajita} />
            <div className="min-w-0">
              <p className="font-titulo text-[11.5pt] font-extrabold leading-none">{ORGANIZACION.programa}</p>
              <p className="mt-[2pt] text-[5pt] leading-tight">
                {ORGANIZACION.lema} · {ORGANIZACION.iglesia}
              </p>
            </div>
          </div>
          <div className="flex items-center gap-[5pt]">
            <Calendario />
            <div className="min-w-0">
              <p className="text-[6pt] font-bold uppercase tracking-wide">{t('tarjetas.impresa.cita')}</p>
              <p className="flex items-center gap-[3pt] whitespace-nowrap text-[7pt]">
                {t('tarjetas.impresa.paraLas')}
                <span className="rounded-[4pt] px-[5pt] py-[1pt] font-titulo text-[15pt] font-extrabold leading-none text-[#fff]" style={{ background: AZUL }}>
                  {hora?.hora}
                </span>
                {hora?.ampm}
              </p>
            </div>
          </div>
          <p className="text-[5.5pt] italic">{t('tarjetas.impresa.aproximada')}</p>
          <p className="text-[5.5pt] font-semibold">{t('tarjetas.impresa.sitio')}</p>
        </div>
        <CuadroQR alt={alt} codigo={tarjeta.codigo} qr={qr} />
      </div>
      <div className="relative h-[0.1in]" style={{ background: `linear-gradient(90deg, ${AZUL} 0 70%, ${NARANJA} 70%)` }} />
    </div>
  )
}
