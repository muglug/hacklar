namespace Lara\Test;

use namespace HH\Lib\Str;

use namespace App\Models;
use namespace Lara;

function check(bool $ok, string $message): void {
  if (!$ok) throw new \RuntimeException($message);
}

async function integration(Lara\Database $db): Awaitable<void> {
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE lara_accounts (id CHAR(64) PRIMARY KEY, password_hash VARCHAR(255), token_hash CHAR(64), expires BIGINT)',
  ));
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
  ));
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE lara_remember (id CHAR(64) PRIMARY KEY, session_id CHAR(64) NOT NULL UNIQUE, salt CHAR(32) NOT NULL, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
  ));
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE lara_account_email_changes (id CHAR(64) PRIMARY KEY, email_hash CHAR(64) NOT NULL, token_hash CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
  ));
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE lara_api_tokens (id CHAR(32) PRIMARY KEY, principal TEXT NOT NULL)',
  ));
  $accounts = new Lara\Accounts($db);
  $email = 'new@example.org';
  $verify = await $accounts->issue(Lara\AccountAction::VERIFY, $email);
  invariant($verify is nonnull, 'New account receives code');
  await $accounts->finish(
    Lara\AccountAction::VERIFY,
    $email,
    $verify,
    'original fixture password',
  );
  $session = await $accounts->login(
    new Lara\Request('POST', '/login'),
    $email,
    'original fixture password',
    true,
  );
  check($session->status === 200, 'Verified user login');
  $obsolete = (new Lara\PasswordHasher(4))->make('original fixture password');
  await $db->execute(
    Lara\Sql::raw('UPDATE lara_accounts SET password_hash = ')->then(
      Lara\Sql::value($obsolete),
    ),
  );
  await $accounts->login(
    new Lara\Request('POST', '/login'),
    $email,
    'original fixture password',
  );
  $changed = (
    await $db->execute(Lara\Sql::raw('SELECT password_hash FROM lara_accounts'))
  )['rows'][0];
  check(
    !Lara\PasswordHasher::configured()->needsRehash(
      ($changed['password_hash'] ?? null) as string,
    ),
    'Rehashed after login',
  );
  $devices = await $db->execute(Lara\Sql::raw('SELECT id FROM lara_remember'));
  check($devices['rows'] === vec[], 'Rehash revokes other devices');
  $reset = await $accounts->issue(Lara\AccountAction::RESET, $email);
  await $accounts->finish(
    Lara\AccountAction::RESET,
    $email,
    $reset,
    'replacement fixture password',
  );
  $remaining = await $db->execute(
    Lara\Sql::raw('SELECT COUNT(*) AS total FROM lara_sessions'),
  );
  check(
    Lara\Value::integer($remaining['rows'][0]['total'] ?? null) === 0,
    'Password reset invalidates sessions',
  );
  $current = await $accounts->login(
    new Lara\Request('POST', '/login'),
    $email,
    'replacement fixture password',
  );
  $cookie = session_request($current)->cookies;
  $csrf = (Lara\Testing\Client::jsonObject($current)['csrf'] ?? null) as string;
  $request = new Lara\Request(
    'POST',
    '/account/email',
    '',
    dict['x-csrf-token' => $csrf],
    $cookie,
  );
  $code = new \HH\Lib\Ref('');
  $newAddress = 'confirmed@example.test';
  await $accounts->requestEmailChange(
    $request,
    $newAddress,
    'replacement fixture password',
    async ($_tx, $token) ==> {
      $code->value = $token;
    },
  );
  await $accounts->checkEmailChange($email, $newAddress, $code->value);
  $changed =
    await $accounts->confirmEmailChange($request, $newAddress, $code->value);
  $verified = await $accounts->verified($newAddress);
  $past = await $accounts->verified($email);
  check(
    $changed->status === 200 && $verified && !$past,
    'Email change moves verified ownership and rotates session',
  );
  // A temporary table shadows any application table on the test connection.
  await $db->execute(Lara\Sql::raw('CREATE TEMPORARY TABLE users (
    id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE,
    bio TEXT, score INTEGER NOT NULL DEFAULT 0
  )'));
  await $db->execute(Lara\Sql::raw('CREATE TEMPORARY TABLE posts (
    id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata JSON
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
  await $db->transaction(async $outer ==> {
    try {
      await $outer->savepoint(async $inner ==> {
        await Models\Users::insert($inner, shape(
          'id' => 91,
          'name' => 'Rollback',
          'email' => 'rollback@example.test',
        ));
        throw new \DomainException('rollback to savepoint');
      });
    } catch (\DomainException $_) {
    }
    check(
      (await Models\Users::find($outer, 91)) is null,
      'Rolled back inner transaction',
    );
    check(
      (await Models\Users::find($outer, 1)) is nonnull,
      'Outer transaction remains usable',
    );
  });
  $users = Models\Users::query($db);
  $row = await Models\Users::find($db, 1);
  check(
    $row is nonnull &&
      $row['name'] === "O'Brien" &&
      $row['bio'] is null &&
      $row['score'] === 0,
    'Shape hydration and defaults',
  );
  check(
    await $users->search("O'Brien")->pluck(#id) === vec[1],
    'Search handles literal quotes',
  );
  check(
    await $users->search('%_!')->count() === 0,
    'Search treats LIKE metacharacters literally',
  );
  await $db->transaction(async $tx ==> {
    await Models\Users::query($tx)->eq(#id, 2)
      ->update(shape('bio' => 'Contains %_!'));
    check(
      await Models\Users::query($tx)->search('Two %_!')->pluck(#id) === vec[2],
      'Search reads transaction writes and matches terms across fields',
    );
    await Models\Users::query($tx)->eq(#id, 2)->update(shape('bio' => null));
  });
  $records = new Models\UsersRecords($db);
  $records->creating(async ($_, $values) ==> {
    $values['name'] = Str\trim($values['name']);
    return $values;
  });
  $records->updating(async ($_, $old, $changes) ==> {
    $changes['score'] = $old['score'] + 1;
    return $changes;
  });
  $records->deleting(async ($_, $old) ==> {
    if ($old['score'] === 0) throw new \DomainException('Needs review');
  });
  $records->listen(async ($_, $event, $old, $new) ==> {
    if ($event === Lara\RecordEvent::UPDATED) {
      invariant($old is nonnull && $new is nonnull, 'Update snapshots');
      if ($new['name'] === 'veto') throw new \DomainException('Rejected');
    }
  });
  $draft =
    shape('id' => 9, 'name' => '  Review  ', 'email' => 'review@example.org');
  $created = await $records->create($draft);
  check($created['name'] === 'Review', 'Creating hook transforms insert');
  try {
    await $records->delete(9);
    invariant_violation('Expected delete veto');
  } catch (\DomainException $_) {
  }
  try {
    await $records->update(9, shape('name' => 'veto'));
    invariant_violation('Expected listener failure');
  } catch (\DomainException $_) {
  }
  check(
    await Models\Users::find($db, 9) === $created,
    'After-write listener failure rolls back',
  );
  $updated = await $records->update(9, shape('name' => 'Revised'));
  check($updated['score'] === 1, 'Updating hook sees locked original');
  await $records->delete(9);
  check(
    await $users->search('Revised')->count() === 0,
    'Deleted model disappears from search',
  );
  try {
    await $db->transaction(async $tx ==> {
      $inner = new Models\UsersRecords($tx);
      $inner->listen(async ($_, $_event, $_old, $_new) ==> {
        throw new \DomainException('Abort');
      });
      try {
        await $inner->create($draft);
      } catch (\DomainException $_) {
      }
    });
    invariant_violation(
      'Caught listener failure must roll back outer transaction',
    );
  } catch (\DomainException $_) {
  }
  check(
    await Models\Users::find($db, 9) is null,
    'Outer transaction was rolled back',
  );
  $post = shape(
    'id' => 21,
    'user_id' => 1,
    'title' => 'First post',
    'rating' => 1.25,
  );
  check(await Models\Posts::insert($db, $post) === 1, 'Post insert');
  $owner = Lara\SelectQuery::column('users', 'id');
  $report = (
    new Lara\SelectQuery(
      'users',
      vec[$owner, Lara\Sql::raw('COUNT(posts.id) AS post_count')],
    )
  )
    ->join(
      'posts',
      $owner->then(Lara\Sql::raw(' = '))
        ->then(Lara\SelectQuery::column('posts', 'user_id')),
      true,
    )
    ->groupBy($owner)
    ->having(Lara\Sql::raw('COUNT(posts.id) > 0'));
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE archived_users (id BIGINT PRIMARY KEY)',
  ));
  await $db->execute(Lara\Sql::raw('INSERT INTO archived_users VALUES (2)'));
  $extra = (
    new Lara\SelectQuery(
      'archived_users',
      vec[Lara\Sql::identifier('id'), Lara\Sql::raw('0 AS post_count')],
    )
  )
    ->where(Lara\Sql::compare('id', Lara\Comparison::EQ, 2));
  $summary = await $report->union($extra, true)
    ->orderBy(Lara\Sql::identifier('id'))
    ->get($db);
  check(
    \HH\Lib\C\count($summary) === 2 &&
      Lara\Value::integer($summary[0]['post_count'] ?? null) === 1 &&
      Lara\Value::integer($summary[1]['id'] ?? null) === 2,
    'Joined, grouped and unioned report',
  );
  $postRow = await Models\Posts::find($db, 21);
  invariant(
    $postRow is nonnull && $row is nonnull,
    'Expected both related models',
  );
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE follows (follower_id BIGINT NOT NULL, followed_id BIGINT NOT NULL, PRIMARY KEY (follower_id,followed_id))',
  ));
  $link = shape('follower_id' => 1, 'followed_id' => 2);
  check(await Models\Follows::insert($db, $link) === 1, 'Insert link');
  check(
    await Models\Follows::find($db, 1, 2) === $link,
    'Find link by composite key',
  );
  check(
    await Models\Follows::insertMany(
      $db,
      vec[shape('follower_id' => 2, 'followed_id' => 1)],
    ) ===
      1,
    'Bulk insert link',
  );
  $following = await Models\Users::following($db, $row)->pluck(#id);
  check($following === vec[2], 'Many-to-many pivot');
  $links = Models\Users::followingLinks($row);
  await $links->attach($db, keyset[2, 3]);
  await $links->detach($db, keyset[2]);
  $loaded =
    await Models\Users::loadFollowing($db, await $users->orderBy(#id)->get());
  check(
    ($loaded[1][0]['id'] ?? 0) === 3 &&
      ($loaded[2][0]['id'] ?? 0) === 1 &&
      ($loaded[3] ?? null) === vec[],
    'Eager many-to-many across parents',
  );
  await $links->sync($db, keyset[2]);
  check(
    await Models\Users::following($db, $row)->pluck(#id) === vec[2],
    'Pivot sync replaces set',
  );
  $follower = await Models\Posts::authorFollower($db, $postRow);
  $followers = await Models\Posts::loadAuthorFollower($db, vec[$postRow]);
  check(
    ($follower['id'] ?? 0) === 2 && ($followers[1] ?? null) === $follower,
    'Single through relationship',
  );
  $feed = await Models\Users::loadFollowingPosts($db, await $users->get());
  check(
    ($feed[2][0]['id'] ?? 0) === 21 && ($feed[1] ?? null) === vec[],
    'Eager through relationship',
  );
  check(
    await Models\Users::followingPosts($db, $row)->get() === vec[],
    'Through relationship query',
  );
  $counts = await Models\Users::countPosts(
    $db,
    await Models\Users::query($db)->orderBy(#id)->get(),
  );
  check(
    $counts === dict[1 => 1, 2 => 0, 3 => 0],
    'Grouped relationship counts include empty parents',
  );
  $authors = await Models\Posts::loadAuthor($db, vec[$postRow]);
  check(($authors[1] ?? null) === $row, 'Batch belongs-to');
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
  $nav = new Lara\Pagination(
    new Lara\Request(
      'GET',
      '/users',
      '',
      dict[],
      dict[],
      dict['sort' => 'id', 'p' => '2'],
    ),
    'p',
    true,
  );
  $simple = await $users->orderBy(#id)->simplePaginate($nav->number(), 2);
  check(
    !$simple['has_more'] &&
      $simple['data'][0]['id'] === 3 &&
      $nav->url(1) === '/users?sort=id&p=1',
    'Simple page and query links',
  );
  $ordered = $users->orderBy(#name)->orderBy(#id, Lara\Direction::DESC);
  $first = await $ordered->cursorPaginate(2);
  $second = await $ordered->cursorPaginate(2, $first['next_cursor']);
  $again = await $ordered->cursorPaginate(2, $second['previous_cursor']);
  check(
    $first['previous_cursor'] is null &&
      $second['next_cursor'] is null &&
      \HH\Lib\C\count($second['data']) === 1 &&
      $first === $again,
    'Bidirectional compound cursor',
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

async function morph_contract(Lara\Database $db): Awaitable<void> {
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE notes (id BIGINT NOT NULL PRIMARY KEY, body VARCHAR(255) NOT NULL, subject_type VARCHAR(40), subject_id BIGINT, CHECK ((subject_type IS NULL) = (subject_id IS NULL)))',
  ));
  check(
    await Models\Posts::insertMany(
      $db,
      vec[
        shape(
          'id' => 2,
          'user_id' => 1,
          'title' => 'Shared key',
          'rating' => null,
        ),
        shape(
          'id' => 21,
          'user_id' => 1,
          'title' => 'New linked post',
          'rating' => 4.5,
        ),
        shape(
          'id' => 22,
          'user_id' => 1,
          'title' => 'Highest rated',
          'rating' => 4.5,
        ),
      ],
    ) ===
      3,
    'Insert polymorphic post parents',
  );
  $post = await Models\Posts::find($db, 2);
  $user = await Models\Users::find($db, 2);
  $author = await Models\Users::find($db, 1);
  invariant(
    $post is nonnull && $user is nonnull && $author is nonnull,
    'Morph parents',
  );
  $top_post = await Models\Users::topPost($db, $author);
  $top_posts = await Models\Users::loadTopPost($db, vec[$author, $user]);
  check(
    ($top_post['id'] ?? null) === 22 &&
      $top_posts === dict[1 => $top_post, 2 => null],
    'One-of-many selects one ordered row per parent with stable tie-breaking',
  );
  $post_query = Models\Posts::query($db)->eq(#user_id, 1);
  check(
    await $post_query->countDistinct(#rating) === 1,
    'Distinct non-null ratings',
  );
  check(
    (float)(await $post_query->sum(#rating)) === 9.0,
    'Sum nullable rating',
  );
  check(
    await $post_query->average(#rating) === 4.5,
    'Average excludes NULL values',
  );
  check(
    await $post_query->min(#title) === 'Highest rated',
    'Typed textual minimum',
  );
  check(await $post_query->max(#id) === 22, 'Typed integer maximum');
  $exists = await $post_query->exists();
  $zero_exists = await $post_query->limit(0)->exists();
  check($exists && !$zero_exists, 'Existence obeys zero limit');
  $empty_query = $post_query->eq(#id, -1);
  $empty_sum = await $empty_query->sum(#rating);
  $empty_average = await $empty_query->average(#rating);
  check($empty_sum === 0 && $empty_average is null, 'Empty aggregate defaults');
  $stats = await Models\Users::summarizePosts(
    $db,
    vec[$author, $user],
    Models\PostsFields#rating,
    $query ==> $query->gt(#id, 2),
  );
  $author_stats = $stats[1] ?? null;
  $user_stats = $stats[2] ?? null;
  check(
    $author_stats is nonnull &&
      $author_stats['count'] === 2 &&
      $author_stats['count_values'] === 2 &&
      (float)$author_stats['sum'] === 9.0 &&
      $author_stats['average'] === 4.5 &&
      $author_stats['min'] === 4.5 &&
      $author_stats['max'] === 4.5 &&
      $user_stats === Models\PostsQuery::emptyStats(),
    'Filtered relationship stats distinguish values and absent groups',
  );
  check(
    await Models\Posts::createNotes(
      $db,
      $post,
      shape('id' => 1, 'body' => 'Post note'),
    ) ===
      1,
    'Create related sets the post alias and key',
  );
  check(
    await Models\Users::createProfileNote(
      $db,
      $user,
      shape('id' => 2, 'body' => 'User note'),
    ) ===
      1,
    'Create related sets the member alias and key',
  );
  check(
    await Models\Notes::insertMany($db, vec[
      shape(
        'id' => 3,
        'body' => 'Orphan',
        'subject_type' => 'post',
        'subject_id' => 999,
      ),
      shape(
        'id' => 4,
        'body' => 'Unassigned',
        'subject_type' => null,
        'subject_id' => null,
      ),
    ]) ===
      2,
    'Bulk insert notes',
  );
  check(
    await Models\Notes::upsert(
      $db,
      shape('id' => 4, 'body' => 'Unassigned'),
      shape('body' => 'Revised'),
    ) >
      0,
    'Update with note upsert',
  );
  $note = await Models\Notes::find($db, 1);
  invariant($note is nonnull, 'Created note');
  await morph_links($db, $note, $post, $user);
  $parent = await Models\Notes::subject($db, $note);
  check(
    $parent is Models\NotesSubjectPost && $parent->row === $post,
    'Read typed parent',
  );
  $rows = await Models\Notes::query($db)->get();
  $parents = await Models\Notes::loadSubject($db, $rows);
  $post_parent = $parents[1] ?? null;
  $member_parent = $parents[2] ?? null;
  check(
    $post_parent is Models\NotesSubjectPost &&
      $post_parent->row === $post &&
      $member_parent is Models\NotesSubjectMember &&
      $member_parent->row === $user &&
      ($parents[3] ?? null) is null &&
      ($parents[4] ?? null) is null,
    'Batch resolves overlapping keys by alias and leaves missing or empty relations null',
  );
  $query = Models\Notes::query($db)->orderBy(#id);
  check(
    await $query->hasSubject()->pluck(#id) === vec[1, 2],
    'Filter to notes with existing parents',
  );
  check(
    await $query->doesntHaveSubject()->pluck(#id) === vec[3, 4],
    'Orphaned and unassigned notes both have missing parents',
  );
  check(
    await $query->whereSubject($member_parent)->pluck(#id) === vec[2],
    'Match a specific parent and alias',
  );
  check(
    await $query->whereSubject(null)->pluck(#id) === vec[4],
    'Match unassigned notes',
  );
  check(
    await $query->whereSubjectPost(
      $parent_query ==> $parent_query->eq(#title, 'Shared key')->limit(1),
    )
      ->pluck(#id) ===
      vec[1],
    'Filter by typed parent fields with a limited related query',
  );
  $combined = $query->anyOf(
    $branch ==> $branch
      ->whereSubjectPost($p ==> $p->eq(#title, 'No matching post'))
      ->whereSubjectMember($m ==> $m->eq(#name, 'Two')),
  );
  check(
    await $combined->pluck(#id) === vec[2],
    'Combining aliases preserves filters on each branch',
  );
  check(
    await Models\Posts::notes($db, $post)->pluck(#id) === vec[1],
    'Post reverse query filters alias',
  );
  $notes = await Models\Posts::loadNotes($db, vec[$post]);
  $counts = await Models\Posts::countNotes($db, vec[$post]);
  check(
    ($notes[2][0]['id'] ?? null) === 1 && $counts === dict[2 => 1],
    'Post eager and count filter alias',
  );
  $profile = await Models\Users::profileNote($db, $user);
  check(($profile['id'] ?? null) === 2, 'Member reverse query filters alias');
  $profiles = await Models\Users::loadProfileNote($db, vec[$user]);
  check(
    $profiles === dict[2 => $profile],
    'One-to-one eager query matches single lookup',
  );
  check(
    await Models\Notes::query($db)->eq(#id, 2)
      ->update(Models\Notes::subjectChanges($post_parent)) ===
      1,
    'Associate notes with a new subject',
  );
  check(
    await Models\Posts::notes($db, $post)->orderBy(#id)->pluck(#id) ===
      vec[1, 2],
    'Reassign typed parent',
  );
  check(
    await Models\Notes::query($db)->eq(#id, 2)
      ->update(Models\Notes::subjectChanges(null)) ===
      1,
    'Dissociate note',
  );
  $detached = await Models\Notes::find($db, 2);
  invariant($detached is nonnull, 'Dissociated note');
  check(
    await Models\Notes::subject($db, $detached) is null,
    'Detached note resolves no parent',
  );
  check(
    await Models\Users::profileNote($db, $user) is null,
    'Member relation cleared',
  );
  $ids = new \HH\Lib\Ref(vec[]);
  await Models\Notes::query($db)->chunkById(2, async $chunk ==> {
    foreach ($chunk as $row)
      $ids->value[] = $row['id'];
  });
  check($ids->value === vec[1, 2, 3, 4], 'All notes in primary-key batches');
  check(
    await Models\Notes::query($db)->gt(#id, 0)->delete() === 4,
    'Delete notes',
  );
  await json_query_contract($db);
}

async function morph_links(
  Lara\Database $db,
  Models\NotesRow $note,
  Models\PostsRow $post,
  Models\UsersRow $user,
): Awaitable<void> {
  await $db->execute(Lara\Sql::raw(
    'CREATE TEMPORARY TABLE note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id))',
  ));
  $existing = shape('note_id' => 1, 'linked_type' => 'post', 'linked_id' => 2);
  check(
    await Models\NoteLinks::insert($db, $existing) === 1,
    'Insert direct pivot record',
  );
  check(
    await Models\NoteLinks::find($db, 1, 'post', 2) === $existing,
    'Find complete pivot key',
  );
  check(
    await Models\NoteLinks::insertMany($db, vec[
      shape('note_id' => 2, 'linked_type' => 'post', 'linked_id' => 2),
    ]) ===
      1,
    'Insert pivot records in bulk',
  );
  await Models\Users::linkedNotesLinks($user)->attach($db, keyset[1]);
  await Models\Posts::linkedNotesLinks($post)->sync($db, keyset[1]);
  check(
    await Models\Posts::linkedNotes($db, $post)->pluck(#id) === vec[1],
    'Read post links',
  );
  check(
    await Models\Users::linkedNotes($db, $user)->pluck(#id) === vec[1],
    'Post sync leaves member links with shared key',
  );
  $post_notes = await Models\Posts::loadLinkedNotes($db, vec[$post]);
  $user_notes = await Models\Users::loadLinkedNotes($db, vec[$user]);
  check(
    $post_notes === dict[2 => vec[$note]] &&
      $user_notes === dict[2 => vec[$note]],
    'Morph pivot eager loading',
  );
  check(
    await Models\Notes::linkedPosts($db, $note)->pluck(#id) === vec[2],
    'Reverse post links',
  );
  check(
    await Models\Notes::linkedMembers($db, $note)->pluck(#id) === vec[2],
    'Reverse member links',
  );
  $posts = await Models\Notes::loadLinkedPosts($db, vec[$note]);
  $members = await Models\Notes::loadLinkedMembers($db, vec[$note]);
  check(
    $posts === dict[1 => vec[$post]] && $members === dict[1 => vec[$user]],
    'Reverse eager loading',
  );
  await Models\Notes::linkedPostsLinks($note)->toggle($db, keyset[2, 21]);
  check(
    await Models\Notes::linkedPosts($db, $note)->pluck(#id) === vec[21],
    'Toggle removes existing and inserts missing links',
  );
  await Models\Notes::linkedMembersLinks($note)->detach($db, keyset[2]);
  check(
    await Models\Notes::linkedMembers($db, $note)->get() === vec[],
    'Reverse detach',
  );
  check(
    await Models\Notes::linkedPosts($db, $note)->pluck(#id) === vec[21],
    'Reverse detach preserves other alias',
  );
}

async function json_query_contract(Lara\Database $db): Awaitable<void> {
  $posts = Models\Posts::query($db);
  check(
    await $posts->eq(#id, 2)
      ->update(shape(
        'metadata' =>
          '{"active":true,"size":3,"codes":["en","de",false,null,3],"some.key":{"flag":null}}',
      )) ===
      1,
    'Store JSON metadata',
  );
  check(
    await $posts->eq(#id, 21)
      ->update(shape(
        'metadata' => '{"active":false,"size":"3","codes":"en","other":null}',
      )) ===
      1,
    'Store string-typed JSON values',
  );
  $ordered = $posts->orderBy(#id);
  check(
    await $ordered->whereJsonEq(#metadata, vec['size'], 3)->pluck(#id) ===
      vec[2],
    'JSON numbers differ from text',
  );
  check(
    await $ordered->whereJsonEq(#metadata, vec['size'], '3')->pluck(#id) ===
      vec[21],
    'JSON text differs from numbers',
  );
  check(
    await $ordered->whereJsonEq(#metadata, vec['active'], true)->pluck(#id) ===
      vec[2],
    'JSON booleans compare by type',
  );
  check(
    await $ordered->whereJsonEq(#metadata, vec['codes', 1], 'de')
      ->pluck(#id) ===
      vec[2],
    'Extract an array member by index',
  );
  check(
    await $ordered->whereJsonEq(#metadata, vec['some.key', 'flag'], null)
      ->pluck(#id) ===
      vec[2],
    'JSON null differs from a missing key and dots in names remain literal',
  );
  check(
    await $ordered->whereJsonHasKey(#metadata, vec['other'])->pluck(#id) ===
      vec[21],
    'Present JSON null counts as a present key',
  );
  check(
    await $ordered->whereJsonHasKey(#metadata, vec['other'], false)
      ->pluck(#id) ===
      vec[2, 22],
    'Detect missing keys in values and SQL NULL columns',
  );
  check(
    await $ordered->whereJsonContains(
      #metadata,
      vec['codes'],
      vec['en', 'de', false, null, 3],
    )
      ->pluck(#id) ===
      vec[2],
    'Require all scalar values in a JSON array',
  );
  check(
    await $ordered->whereJsonContains(#metadata, vec['codes'], vec['en'], false)
      ->pluck(#id) ===
      vec[21, 22],
    'Exclude matches without dropping non-arrays or SQL NULL',
  );
  check(
    await $ordered
      ->whereJsonLength(#metadata, vec['codes'], Lara\Comparison::GT, 1)
      ->pluck(#id) ===
      vec[2],
    'Array length filter',
  );
  check(
    await $ordered->pluckJson(#metadata, vec['active']) ===
      vec[true, false, null],
    'Projected booleans and absent JSON values retain their native types',
  );
  check(
    await $ordered->pluckJson(#metadata, vec['codes']) ===
      vec[vec['en', 'de', false, null, 3], 'en', null],
    'Project structured JSON and strings',
  );
  check(
    await $ordered->whereJsonIn(#metadata, vec['size'], vec[3, '3'])
      ->pluck(#id) ===
      vec[2, 21],
    'Match JSON values from a type-aware list',
  );
  check(
    await $posts->eq(#id, 22)->update(shape('metadata' => '{"size":10}')) === 1,
    'Create another numeric JSON sort value',
  );
  check(
    await $posts->whereJsonIn(#metadata, vec['size'], vec[3, 10])
      ->orderByJson(#metadata, vec['size'], Lara\Direction::DESC)
      ->orderBy(#id)
      ->pluck(#id) ===
      vec[22, 2],
    'Order JSON numbers numerically with a secondary column',
  );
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
    await morph_contract($db);
    echo (string)$db->dialect()." integration passed\n";
  } finally {
    await $db->close();
  }
}
