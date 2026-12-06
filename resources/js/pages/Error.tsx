import { Head, Link } from '@inertiajs/react';

export default function ErrorPage({ error: { message } }: { error: { status: number; message: string } }) {
  return <main><Head title={message} /><h1>{message}</h1><Link href="/app">All people</Link></main>;
}
