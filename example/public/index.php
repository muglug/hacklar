<?hh
<<__EntryPoint>>
async function serve_example(): Awaitable<void> {
  $db = await \App\connect();
  try {
    $response = await \App\application($db)->handle(\Lara\Request::capture());
    $response->send();
  } finally {
    await $db->close();
  }
}
