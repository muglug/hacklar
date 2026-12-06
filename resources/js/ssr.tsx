import process from 'node:process';
import { createInertiaApp } from '@inertiajs/react';
import createServer from '@inertiajs/react/server';
import { renderToString } from 'react-dom/server';
import { resolve } from './pages';

createServer(page => createInertiaApp({
  page, resolve, render: renderToString,
  setup: ({ App, props }) => <App {...props} />,
}), { host: '127.0.0.1', port: Number(process.env.INERTIA_SSR_PORT || 13714) });
