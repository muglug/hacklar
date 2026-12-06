namespace Lara\Test;

use namespace HH\Lib\Str;

use namespace App\Models;
use namespace Lara;

function check(bool $ok, string $message): void {
  if (!$ok) throw new \RuntimeException($message);
}

async function integration(Lara\Database $db): Awaitable<void> {
  // A temporary table shadows any application table on the test connection.
  await $db->execute(Lara\Sql::raw('CREATE TEMPORARY TABLE users (
    id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE,
    bio TEXT, score INTEGER NOT NULL DEFAULT 0
  )'));
  await $db->execute(Lara\Sql::raw('CREATE TEMPORARY TABLE posts (
    id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE
  )'));
  $alice = shape('id' => 1, 'name' => "O'Brien", 'email' => 'one@example.org');
  check(await Models\Users::insert($db, $alice) === 1, 'Insert');
  check(
    await Models\Users::insertMany($db, vec[
      shape('id' => 2, 'name' => 'Two', 'email' => 'two@example.org'),
      shape('email' => 'three@example.org', 'id' => 3, 'name' => 'Three'),
    ]) ===
      2,
    'Bulk insert',
  );
  $users = Models\Users::query($db);
  $row = await Models\Users::find($db, 1);
  check(
    $row is nonnull &&
      $row['name'] === "O'Brien" &&
      $row['bio'] is null &&
      $row['score'] === 0,
    'Shape hydration and defaults',
  );
  $post = shape(
    'id' => 21,
    'user_id' => 1,
    'title' => 'First post',
    'rating' => 1.25,
  );
  check(await Models\Posts::insert($db, $post) === 1, 'Post insert');
  $postRow = await Models\Posts::find($db, 21);
  invariant(
    $postRow is nonnull && $row is nonnull,
    'Expected both related models',
  );
  $byRating = Models\Posts::query($db)->eq(#rating, 1.25)
    ->notEq(#rating, null)
    ->between(#rating, 1.0, 2.0)
    ->whereIn(#rating, vec[null, 1.25]);
  $ratingSql = $byRating->toSql();
  check(
    $ratingSql->bindings() === vec[1.25, 1.0, 2.0, null, 1.25],
    'Nullable float bindings',
  );
  check(await $byRating->count() === 1, 'Nullable float predicates');
  $author = await Models\Posts::author($db, $postRow);
  check(
    $postRow['rating'] === 1.25 && $author === $row,
    'Belongs-to and nullable float hydration',
  );
  check(
    await Models\Users::posts($db, $row)->pageAfter(null, 3)->pluck(#title) ===
      vec['First post'],
    'Has-many with typed filtering',
  );
  $grouped = await Models\Users::loadPosts($db, await $users->get());
  check(
    ($grouped[1] ?? null) === vec[$postRow] && ($grouped[2] ?? null) === vec[],
    'Eager-loaded relationships',
  );
  $postChunks = new Vector<int>(vec[]);
  await Models\Posts::query($db)->chunkById(1, async $chunk ==> {
    $postChunks->add($chunk[0]['id']);
  });
  check(vec($postChunks) === vec[21], 'Post keyset iteration');
  check(await Models\Posts::insertMany($db, vec[]) === 0, 'Empty bulk insert');
  check(
    await Models\Posts::upsert($db, $post, shape('title' => 'Revised')) > 0,
    'Post upsert',
  );
  check(
    await Models\Posts::query($db)->eq(#id, 21)
      ->update(shape('rating' => null)) ===
      1,
    'Nullable update',
  );
  check(
    await Models\Posts::query($db)->eq(#id, 21)->delete() === 1,
    'Delete post',
  );
  $page = await $users->orderBy(#id)->paginate(2, 2);
  check(
    $page['total'] === 3 &&
      $page['last_page'] === 2 &&
      $page['data'][0]['id'] === 3,
    'Pagination',
  );
  $ids = new Vector<int>(vec[]);
  await $users->orderBy(#name)
    ->chunkById(1, async $chunk ==> {
      $ids->add($chunk[0]['id']);
    });
  check(
    vec($ids) === vec[1, 2, 3],
    'Keyset iteration takes precedence over prior order',
  );
  $branch = $users->whereIn(#id, vec[2, 3])
    ->between(#score, 0, 5)
    ->anyOf($q ==> $q->like(#name, 'Tw%')->eq(#name, 'Three'))
    ->orderBy(#id, Lara\Direction::DESC);
  $sql = $branch->limit(1)->toSql();
  check(
    $sql->bindings() === vec[2, 3, 0, 5, 'Tw%', 'Three', 1] &&
      Str\contains($sql->text(), '(`name` LIKE ? OR `name` = ?)'),
    'SQL and bindings',
  );
  check(
    await $branch->pluck(#id) === vec[3, 2],
    'Typed pluck, grouping and ordering',
  );
  check(await $users->whereIn(#id, vec[])->count() === 0, 'Empty IN');
  check(
    await $users->eq(#name, "O'Brien")->count() === 1,
    'Quoted string equality',
  );
  check(await $users->eq(#bio, null)->count() === 3, 'NULL equality');
  check(await $users->eq(#name, "x' OR 1=1 --")->count() === 0, 'Bound value');
  check(
    await $users->notEq(#name, 'Two')->lt(#id, 3)->count() === 1,
    'Comparison',
  );
  check(
    await $users->pageAfter(1, 1)->getSummary() ===
      vec[shape('id' => 2, 'name' => 'Two')],
    'Keyset projection',
  );
  check(await $users->limit(0)->first() is null, 'Empty first');
  check(await $users->eq(#id, 1)->update(shape('score' => 7)) === 1, 'Update');
  check(
    await Models\Users::upsert($db, $alice, shape('score' => 9)) > 0,
    'Upsert',
  );
  check(
    await $users->eq(#score, 9)->pluck(#name) === vec["O'Brien"],
    'Conflict payload',
  );
  try {
    await $users->delete();
    throw new \RuntimeException('Expected unfiltered delete to fail');
  } catch (\HH\InvariantException $_) {
  }
  try {
    await $db->transaction(async $tx ==> {
      await Models\Users::query($tx)->eq(#id, 1)
        ->update(shape('name' => 'rolled back'));
      throw new \DomainException('rollback');
    });
    throw new \RuntimeException('Expected rollback');
  } catch (\DomainException $_) {
  }
  check(await $users->eq(#id, 1)->pluck(#name) === vec["O'Brien"], 'Rollback');
  // A statement failure poisons the transaction even if the callback catches it.
  $failed = false;
  try {
    await $db->transaction(async $tx ==> {
      await Models\Users::query($tx)->eq(#id, 1)->update(shape('score' => 99));
      try {
        await Models\Users::insert($tx, $alice);
      } catch (\Exception $_) {
      }
    });
  } catch (\Exception $_) {
    $failed = true;
  }
  $afterFailure = await $users->eq(#id, 1)->pluck(#score);
  check($failed && $afterFailure === vec[9], 'Failed statement must roll back');
  $expired = await $db->transaction(async $tx ==> $tx);
  try {
    await Models\Users::find($expired, 1);
    throw
      new \LogicException('Expected an expired transaction to reject queries');
  } catch (\HH\InvariantException $_) {
  }
  try {
    await Models\Users::insertMany($db, vec[
      shape('id' => 5, 'name' => 'Five', 'email' => 'five@example.org'),
      shape(
        'id' => 6,
        'name' => 'Six',
        'email' => 'six@example.org',
        'score' => 3,
      ),
    ]);
    throw new \LogicException('Expected bulk field mismatch');
  } catch (\HH\InvariantException $_) {
  }
  check(await $users->count() === 3, 'Rejected batch must leave no rows');
  // The outside query must queue behind the whole transaction.
  concurrent {
    $affected = await $db->transaction(async $tx ==> {
      $q = Models\Users::query($tx)->eq(#id, 2);
      if ($tx->dialect() === Lara\Dialect::MYSQL) {
        check(await $q->forUpdate()->first() is nonnull, 'Locking read');
      }
      await \HH\Asio\usleep(10000);
      return await $q->update(shape('score' => 15));
    });
    $scores = await $users->eq(#id, 2)->pluck(#score);
  }
  check(
    $affected === 1 && $scores === vec[15],
    'Transaction isolation on shared connection',
  );
  $large = Str\repeat("a?%b'", 10000);
  $echo = await $db->execute(
    Lara\Sql::raw('SELECT ')->then(Lara\Sql::value($large))
      ->then(Lara\Sql::raw(' AS payload')),
  );
  check(
    ($echo['rows'][0]['payload'] ?? null) === $large,
    'Large bound value round trip',
  );
  if ($db->dialect() === Lara\Dialect::MYSQL) {
    $query = $db->execute(Lara\Sql::raw('SELECT SLEEP(0.12)'));
    await \HH\Asio\usleep(10000);
    check(
      !\HH\Asio\has_finished($query),
      'Event loop must resume during a MySQL query',
    );
    await $query;
  }
  check(await $users->eq(#id, 3)->delete() === 1, 'Delete');
  $app = \App\application($db);
  $r = await $app->handle(
    new Lara\Request(
      'POST',
      '/users',
      '{"id":4,"name":"Four","email":"four@example.org"}',
    ),
  );
  check(
    $r->status === 201 &&
      ($r->headers['X-Content-Type-Options'] ?? null) === 'nosniff',
    'Form and middleware',
  );
  $found = await $app->handle(new Lara\Request('GET', '/users/4'));
  check(
    $found->status === 200 && $found->body === $r->body,
    'Typed route model binding',
  );
  foreach (
    vec[
      tuple('GET', '/users/999', '', 404),
      tuple('GET', '/users/no', '', 404),
      tuple('DELETE', '/users', '', 405),
      tuple('POST', '/users', 'invalid', 400),
      tuple('POST', '/users', '{}', 422),
      tuple('GET', '/users', '', 200),
    ] as list($method, $path, $body, $status)
  ) {
    $response = await $app->handle(new Lara\Request($method, $path, $body));
    check(
      $response->status === $status,
      $method.' '.$path.' expected '.(string)$status,
    );
  }
}

<<__EntryPoint>>
async function run_integration(): Awaitable<void> {
  if (\App\setting('DB_CONNECTION', 'sqlite') === 'mysql')
    $db = await \App\connect();
  else
    $db =
      await Lara\SqliteDriver::connect(':memory:', '/unused/no-hhvm-worker');
  try {
    await integration($db);
    echo (string)$db->dialect()." integration passed\n";
  } finally {
    await $db->close();
  }
}
