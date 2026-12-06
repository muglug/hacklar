import { Head, Link } from '@inertiajs/react';

export default function Profile({ name, bio }: { name: string; bio: string | null }) {
  return <main><Head title={name} /><nav><Link href="/app">All people</Link></nav>
    <h1>{name}</h1>{bio && <p>{bio}</p>}
  </main>;
}
