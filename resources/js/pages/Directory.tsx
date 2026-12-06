import { Head, Link, router, usePage } from '@inertiajs/react';
import { useState } from 'react';
import { csrfToken } from '../session';
type Person = { id: string; name: string };

type DirectoryProps = {
  people: Person[];
  query: string;
  announcement?: string | null;
  old?: Record<string, string>;
  errors?: Record<string, string>;
};

export default function Directory({ people, query, announcement, old = {}, errors = {} }: DirectoryProps) {
  const { notice } = usePage().flash;
  const [status, setStatus] = useState<'ready' | 'signing-out' | 'error'>('ready');
  async function signOut() {
    setStatus('signing-out');
    try {
      router.post('/logout', {}, {
        headers: { 'X-CSRF-Token': await csrfToken() },
        preserveState: false,
        onFinish: () => setStatus('ready'),
      });
    } catch {
      setStatus('error');
    }
  }
  return <main><Head title="People" /><h1>People</h1>
    {typeof notice === 'string' && <p role="status">{notice}</p>}
    {announcement && <p aria-label="Latest announcement">{announcement}</p>}
    {announcement !== undefined && <button type="button" onClick={() => void signOut()}
      disabled={status === 'signing-out'}>Sign out</button>}
    {status === 'error' && <p role="alert">Your session expired. Reload this page to continue.</p>}
    <form action="/app" method="get" className="flex gap-2 mb-5">
      <input aria-label="Search people" name="q" type="search" maxLength={256}
        defaultValue={query} placeholder="Search people" className="border rounded px-3 py-2 grow" />
      <button type="submit" className="px-4 rounded bg-emerald-900 text-white">Search</button>
    </form>
    {people.length ? <ul>{people.map(person => <li key={person.id}>
      <Link href={'/app/users/' + person.id}>{person.name}</Link></li>)}</ul>
      : <p>{query ? 'No matching people.' : 'No users yet.'}</p>}
    <form action="/users" method="post" className="grid gap-3 mt-8">
      <h2>Add a person</h2>
      {(['id', 'name', 'email'] as const).map(field => <div key={field}>
        <label htmlFor={'person-' + field}>{{ id: 'ID', name: 'Name', email: 'Email' }[field]}</label>
        <input id={'person-' + field} name={field} type={{ id: 'number', name: 'text', email: 'email' }[field]}
          min={field === 'id' ? 1 : undefined} required defaultValue={old[field] ?? ''}
          aria-invalid={Boolean(errors[field])} aria-describedby={errors[field] ? 'error-' + field : undefined}
          className="block border rounded px-3 py-2 w-full" />
        {errors[field] && <p id={'error-' + field} role="alert">{errors[field]}</p>}
      </div>)}
      <button type="submit" className="justify-self-start px-4 py-2 rounded bg-emerald-900 text-white">Add person</button>
    </form>
  </main>;
}
