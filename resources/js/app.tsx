import '@vitejs/plugin-react/preamble';
import '../css/app.css';
import { createInertiaApp } from '@inertiajs/react';
import { createRoot, hydrateRoot } from 'react-dom/client';
import { resolve } from './pages';
import { liveUpdates } from './live';

void createInertiaApp({
  resolve,
  live: liveUpdates(),
  setup({ el, App, props }) {
    if (el.dataset.serverRendered === 'true') hydrateRoot(el, <App {...props} />);
    else createRoot(el).render(<App {...props} />);
  },
});
