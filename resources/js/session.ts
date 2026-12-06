export async function csrfToken(): Promise<string> {
  const session = await fetch('/me', { headers: { Accept: 'application/json' } });
  const token = session.headers.get('X-CSRF-Token');
  if (!session.ok || !token) throw new Error('Sign in to continue');
  return token;
}
