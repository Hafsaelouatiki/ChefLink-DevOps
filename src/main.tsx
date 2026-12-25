// Importation de StrictMode depuis React.
// StrictMode aide à détecter les erreurs et les mauvaises pratiques pendant le développement.
import { StrictMode } from 'react'

// Importation de createRoot qui permet d'afficher l'application React dans la page HTML.
import { createRoot } from 'react-dom/client'

// Importation du fichier CSS global de l'application.
import './index.css'

// Importation du composant principal App.
import App from './App.tsx'

// Recherche de l'élément HTML ayant l'id "root"
// puis création de la racine React à l'intérieur de cet élément.
createRoot(document.getElementById('root')!).render(

  // StrictMode est utilisé uniquement pour le développement.
  // Il aide à repérer certains problèmes dans l'application.
  <StrictMode>

    {/* Affichage du composant principal App */}
    <App />

  </StrictMode>,
)