<?hh
<<__EntryPoint>>
async function serve_example(): Awaitable<void> {
  require_once __DIR__.'/../bootstrap.hack';
  \App\load_app();
  $db = await \App\connect();
  try {
    $response = await \App\application($db)->handle(\Lara\Request::capture());
    $response->send();
  } finally {
    await $db->close();
  }
}
