import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter } from 'react-router-dom'
import './i18n/config'
import './index.css'
import App from './App'
import { escucharInstalacion, registrarServicio } from './datos/instalar'

//  Antes de pintar: Chrome avisa muy pronto que se puede instalar como app.
escucharInstalacion()
registrarServicio()

createRoot(document.getElementById('root')).render(
  <StrictMode>
    <BrowserRouter>
      <App />
    </BrowserRouter>
  </StrictMode>,
)
