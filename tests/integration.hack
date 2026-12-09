namespace Hacklar\Test;

use namespace HH\Lib\{Str, Vec};

use namespace App\Models;
use namespace Hacklar;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Pagination\{Cursor, CursorPaginator, Paginator};

function check(bool $ok, string $message): void {
    if (!$ok) throw new \RuntimeException($message);
}

async function integration(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_accounts (email VARCHAR(254) NOT NULL PRIMARY KEY, password VARCHAR(255) NOT NULL, email_verified_at TIMESTAMP NULL, created_at TIMESTAMP NULL, updated_at TIMESTAMP NULL)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE password_reset_tokens (email VARCHAR(255) NOT NULL PRIMARY KEY, token VARCHAR(255) NOT NULL, created_at TIMESTAMP NULL)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_remember (id CHAR(64) PRIMARY KEY, session_id CHAR(64) NOT NULL UNIQUE, salt CHAR(32) NOT NULL, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_account_email_changes (email VARCHAR(254) NOT NULL PRIMARY KEY, new_email VARCHAR(254) NOT NULL, token_hash CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_api_tokens (id CHAR(32) PRIMARY KEY, principal TEXT NOT NULL)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_session_data (id VARCHAR(255) PRIMARY KEY, user_id VARCHAR(255), ip_address VARCHAR(45), user_agent TEXT, payload TEXT NOT NULL, last_activity BIGINT NOT NULL)',
    ));
    $accounts = new \App\AccountProvider($db, \Hacklar\Hashing::configured());
    $guard = \Illuminate\Auth\SessionGuard::withProvider<\App\Account>(
        new Hacklar\BrowserAuth($db),
        $accounts,
        $account ==> $account->email,
    );
    $email = 'new@example.org';
    await Hacklar\Writes::insert($db, 'lara_accounts', vec[dict[
        'email' => $email,
        'password' => $accounts->getHasher()->make('original fixture password'),
        'email_verified_at' => '2026-01-01 00:00:00',
    ]]);
    $session = await $guard->attempt(
        new \Illuminate\Http\Request('POST', '/login'),
        dict['email' => $email, 'password' => 'original fixture password'],
        true,
    );
    check($session?->status === 200, 'Verified user login');
    $obsolete = (
        new \Illuminate\Hashing\BcryptHasher(dict['rounds' => 4])
    )->make('original fixture password');
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_accounts SET password = ')->then(
            Hacklar\Sql::value($obsolete),
        ),
    );
    await $guard->attempt(
        new \Illuminate\Http\Request('POST', '/login'),
        dict['email' => $email, 'password' => 'original fixture password'],
    );
    $changed = (
        await $db->execute(
            Hacklar\Sql::raw('SELECT password FROM lara_accounts'),
        )
    )['rows'][0];
    check(
        !\Hacklar\Hashing::configured()->needsRehash(
            ($changed['password'] ?? null) as string,
        ),
        'Rehashed after login',
    );
    $broker = \App\accountPasswords($db, $accounts)->broker();
    $account = await $accounts->retrieveById($email) as nonnull;
    $reset = await $broker->createToken($account);
    $status = await $broker->reset(
        dict[
            'email' => $email,
            'token' => $reset,
            'password' => 'replacement fixture password',
        ],
        ($user, $password) ==> \App\resetAccountPassword(
            $db,
            new \App\AccountEvents(),
            $accounts->getHasher(),
            $user,
            $reset,
            $password,
        ),
    );
    $remaining = await $db->execute(Hacklar\Sql::raw(
        'SELECT (SELECT COUNT(*) FROM lara_sessions) + (SELECT COUNT(*) FROM lara_remember) + (SELECT COUNT(*) FROM password_reset_tokens) AS total',
    ));
    check(
        $status === \Illuminate\Contracts\Auth\PasswordBroker::PASSWORD_RESET &&
            Hacklar\Value::integer($remaining['rows'][0]['total'] ?? null) ===
                0,
        'Password reset invalidates sessions and the token',
    );
    $current = await $guard->attempt(
        new \Illuminate\Http\Request('POST', '/login'),
        dict['email' => $email, 'password' => 'replacement fixture password'],
    ) as nonnull;
    $cookie = session_request($current)->cookies;
    $csrf = (
        (
            (new \Illuminate\Testing\TestResponse($current))->json()
                as dict<_, _>
        )['csrf'] ??
        null
    ) as string;
    $request = new \Illuminate\Http\Request(
        'POST',
        '/account/email',
        '',
        dict['x-csrf-token' => $csrf],
        $cookie,
    );
    $code = new \HH\Lib\Ref('');
    $newAddress = 'confirmed@example.test';
    $account = await $accounts->retrieveById($email) as nonnull;
    await \App\requestAccountEmailChange(
        $db,
        $accounts,
        $account,
        $newAddress,
        'replacement fixture password',
        async ($_tx, $token) ==> {
            $code->value = $token;
        },
    );
    await \App\assertAccountEmailChange($db, $email, $newAddress, $code->value);
    $changed = await \App\confirmAccountEmailChange(
        $db,
        $guard,
        $request,
        $account,
        $newAddress,
        $code->value,
    );
    $verified =
        (await $accounts->retrieveById($newAddress))?->hasVerifiedEmail();
    $past = await $accounts->retrieveById($email);
    check(
        $changed->status === 200 && $verified === true && $past is null,
        'Email change moves verified ownership and rotates session',
    );
    // A temporary table shadows any application table on the test connection.
    await $db->execute(Hacklar\Sql::raw('CREATE TEMPORARY TABLE users (
    id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE,
    bio TEXT, score INTEGER NOT NULL DEFAULT 0
  )'));
    await $db->execute(Hacklar\Sql::raw('CREATE TEMPORARY TABLE posts (
    id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata JSON
  )'));
    $alice =
        shape('id' => 1, 'name' => "O'Brien", 'email' => 'one@example.org');
    check(await Models\Users::insert($alice, $db) === 1, 'Insert');
    check(
        await Models\Users::insertMany(
            vec[
                shape('id' => 2, 'name' => 'Two', 'email' => 'two@example.org'),
                shape(
                    'email' => 'three@example.org',
                    'id' => 3,
                    'name' => 'Three',
                ),
            ],
            $db,
        ) ===
            2,
        'Bulk insert',
    );
    await $db->transaction(async $outer ==> {
        try {
            await $outer->savepoint(async $inner ==> {
                await Models\Users::insert(
                    shape(
                        'id' => 91,
                        'name' => 'Rollback',
                        'email' => 'rollback@example.test',
                    ),
                    $inner,
                );
                throw new \DomainException('rollback to savepoint');
            });
        } catch (\DomainException $_) {
        }
        check(
            (await Models\Users::findRow(91, $outer)) is null,
            'Rolled back inner transaction',
        );
        check(
            (await Models\Users::findRow(1, $outer)) is nonnull,
            'Outer transaction remains usable',
        );
    });
    $users = Models\Users::query($db);
    $row = await Models\Users::findRow(1, $db);
    check(
        $row is nonnull &&
            $row['name'] === "O'Brien" &&
            $row['bio'] is null &&
            $row['score'] === 0,
        'Shape hydration and defaults',
    );
    check(
        await (clone $users)->search("O'Brien")->pluck(#id) === vec[1],
        'Search handles literal quotes',
    );
    check(
        await (clone $users)->search('%_!')->count() === 0,
        'Search treats LIKE metacharacters literally',
    );
    await $db->transaction(async $tx ==> {
        await Models\Users::query($tx)->where(#id, 2)
            ->update(shape('bio' => 'Contains %_!'));
        check(
            await Models\Users::query($tx)->search('Two %_!')->pluck(#id) ===
                vec[2],
            'Search reads transaction writes and matches terms across fields',
        );
        await Models\Users::query($tx)->where(#id, 2)
            ->update(shape('bio' => null));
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
        if ($event === Hacklar\RecordEvent::UPDATED) {
            invariant($old is nonnull && $new is nonnull, 'Update snapshots');
            if ($new['name'] === 'veto') throw new \DomainException('Rejected');
        }
    });
    $draft = shape(
        'id' => 9,
        'name' => '  Review  ',
        'email' => 'review@example.org',
    );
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
        await Models\Users::findRow(9, $db) === $created,
        'After-write listener failure rolls back',
    );
    $updated = await $records->update(9, shape('name' => 'Revised'));
    check($updated['score'] === 1, 'Updating hook sees locked original');
    await $records->delete(9);
    check(
        await (clone $users)->search('Revised')->count() === 0,
        'Deleted model disappears from search',
    );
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
    check(
        await Models\Users::findRow(9, $db) is nonnull,
        'Caught listener exception permits the outer transaction to commit',
    );
    await Models\Users::query($db)->where(#id, 9)->delete();
    $post = shape(
        'id' => 21,
        'user_id' => 1,
        'title' => 'First post',
        'rating' => 1.25,
    );
    check(await Models\Posts::insert($post, $db) === 1, 'Post insert');
    $owner = \Hacklar\Sql::column('users', 'id');
    $report = (
        new \HackCompat\Database\ReportQuery(
            'users',
            vec[$owner, Hacklar\Sql::raw('COUNT(posts.id) AS post_count')],
        )
    )
        ->join(
            'posts',
            $owner->then(Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::column('posts', 'user_id')),
            true,
        )
        ->groupBy($owner)
        ->having(Hacklar\Sql::raw('COUNT(posts.id) > 0'));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE archived_users (id BIGINT PRIMARY KEY)',
    ));
    await $db->execute(
        Hacklar\Sql::raw('INSERT INTO archived_users VALUES (2)'),
    );
    $extra = (
        new \HackCompat\Database\ReportQuery(
            'archived_users',
            vec[
                Hacklar\Sql::identifier('id'),
                Hacklar\Sql::raw('0 AS post_count'),
            ],
        )
    )
        ->where(Hacklar\Sql::compare('id', Hacklar\Comparison::EQ, 2));
    $summary = await (clone $report)->union($extra, true)
        ->orderBy(Hacklar\Sql::identifier('id'))
        ->get($db);
    check(
        \HH\Lib\C\count($summary) === 2 &&
            Hacklar\Value::integer($summary[0]['post_count'] ?? null) === 1 &&
            Hacklar\Value::integer($summary[1]['id'] ?? null) === 2,
        'Joined, grouped and unioned report',
    );
    $postModel = await Models\Posts::find(21, $db);
    $member = await Models\Users::find(1, $db);
    invariant(
        $postModel is nonnull && $member is nonnull,
        'Expected both related models',
    );
    // Not temporary: the pivot subqueries name the table twice in one
    // statement, which MySQL refuses for temporary tables.
    await $db->execute(Hacklar\Sql::raw('DROP TABLE IF EXISTS follows'));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TABLE follows (follower_id BIGINT NOT NULL, followed_id BIGINT NOT NULL, PRIMARY KEY (follower_id,followed_id))',
    ));
    $link = shape('follower_id' => 1, 'followed_id' => 2);
    check(await Models\Follows::insert($link, $db) === 1, 'Insert link');
    check(
        await Models\Follows::findRow(1, 2, $db) === $link,
        'Find link by composite key',
    );
    check(
        await Models\Follows::insertMany(
            vec[shape('follower_id' => 2, 'followed_id' => 1)],
            $db,
        ) ===
            1,
        'Bulk insert link',
    );
    $following = await $member->following()->pluck(#id);
    check($following === vec[2], 'Many-to-many pivot');
    $links = $member->following();
    await $links->attach($db, keyset[2, 3]);
    await $links->detach($db, keyset[2]);
    $loaded = await Models\Users::loadFollowing(
        $db,
        await (clone $users)->orderBy(#id)->get(),
    );
    check(
        ($loaded[1][0] ?? null)?->getAttribute(#id) === 3 &&
            ($loaded[2][0] ?? null)?->getAttribute(#id) === 1 &&
            ($loaded[3] ?? null) === vec[],
        'Eager many-to-many across parents',
    );
    await $links->sync($db, keyset[2]);
    check(
        await $member->following()->pluck(#id) === vec[2],
        'Pivot sync replaces set',
    );
    $relation = $member->following();
    $relationIds = await $relation->pluck(#id);
    $relationResults = await $relation->getResults();
    check(
        $relationIds === vec[2] &&
            Vec\map($relationResults, $u ==> $u->getAttribute(#id)) ===
                vec[2] &&
            $relation->getTable() === 'follows' &&
            $relation->getForeignPivotKeyName() === 'follower_id' &&
            $relation->getRelatedPivotKeyName() === 'followed_id' &&
            $relation->getParentKeyName() === 'id' &&
            $relation->getQualifiedForeignPivotKeyName() ===
                'follows.follower_id' &&
            $relation->getQualifiedRelatedPivotKeyName() ===
                'follows.followed_id' &&
            $relation->getQualifiedParentKeyName() === 'users.id' &&
            $relation->getRelationName() === 'following',
        'Many-to-many relations read through the related query',
    );
    await $member->following()->syncWithoutDetaching($db, keyset[3]);
    check(
        await $member->following()->orderBy(#id)->pluck(#id) === vec[2, 3],
        'syncWithoutDetaching keeps existing links',
    );
    $pivotLinks = $member->following();
    $allIds = await $pivotLinks->allRelatedIds();
    $onlyThree = await $member->following()
        ->wherePivot('followed_id', Hacklar\Comparison::EQ, 3)
        ->pluck(#id);
    $either = await $member->following()
        ->wherePivotIn('followed_id', vec[2])
        ->orWherePivot('followed_id', Hacklar\Comparison::EQ, 3)
        ->pluck(#id);
    $notTwo = await $member->following()
        ->wherePivotNotIn('followed_id', vec[2])
        ->wherePivotNotNull('followed_id')
        ->wherePivotBetween('followed_id', tuple(1, 5))
        ->pluck(#id);
    $none = await $member->following()
        ->wherePivotNull('followed_id')
        ->pluck(#id);
    $excluded = await $member->following()
        ->wherePivotNotBetween('followed_id', tuple(1, 5))
        ->orWherePivotIn('followed_id', vec[99])
        ->orWherePivotNotIn('followed_id', vec[2, 3])
        ->orWherePivotNull('followed_id')
        ->orWherePivotBetween('followed_id', tuple(50, 60))
        ->orWherePivotNotBetween('followed_id', tuple(0, 2))
        ->pluck(#id);
    $any = await $member->following()
        ->wherePivotNull('followed_id')
        ->orWherePivotNotNull('followed_id')
        ->pluck(#id);
    check(
        Vec\sort($allIds) === vec[2, 3] &&
            $onlyThree === vec[3] &&
            Vec\sort($either) === vec[2, 3] &&
            $notTwo === vec[3] &&
            $none === vec[] &&
            $excluded === vec[3] &&
            Vec\sort($any) === vec[2, 3] &&
            $pivotLinks->getRelatedKeyName() === 'id' &&
            $pivotLinks->getQualifiedRelatedKeyName() === 'users.id' &&
            $pivotLinks->qualifyPivotColumn('followed_id') ===
                'follows.followed_id' &&
            $pivotLinks->qualifyPivotColumn('x.y') === 'x.y',
        'Pivot filters select related rows through the pivot table',
    );
    await $member->following()->sync($db, keyset[2]);
    $follower = await $postModel->authorFollower()->getResults();
    $followers = await Models\Posts::loadAuthorFollower($db, vec[$postModel]);
    check(
        $follower?->getAttribute(#id) === 2 &&
            ($followers[1] ?? null)?->getAttribute(#id) === 2,
        'Single through relationship',
    );
    $feed = await Models\Users::loadFollowingPosts(
        $db,
        await (clone $users)->get(),
    );
    check(
        ($feed[2][0] ?? null)?->getAttribute(#id) === 21 &&
            ($feed[1] ?? null) === vec[],
        'Eager through relationship',
    );
    check(
        await $member->followingPosts()->get() === vec[],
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
    $authors = await Models\Posts::loadAuthor($db, vec[$postModel]);
    check(
        ($authors[1] ?? null)?->toRow() === $row &&
            ($authors[1] ?? null)?->getConnection() === $db,
        'Batch belongs-to returns an attached author',
    );
    $byRating = Models\Posts::query($db)->where(#rating, 1.25)
        ->where(#rating, null, \Hacklar\Comparison::NE)
        ->whereBetween(#rating, tuple(1.0, 2.0))
        ->whereIn(#rating, vec[null, 1.25]);
    $ratingSql = (clone $byRating)->toSql();
    check(
        (clone $ratingSql)->bindings() === vec[1.25, 1.0, 2.0, null, 1.25],
        'Nullable float bindings',
    );
    check(await (clone $byRating)->count() === 1, 'Nullable float predicates');
    $authorRelation = $postModel->author();
    $author = await $authorRelation->getResults();
    check(
        $postModel->getAttribute(#rating) === 1.25 &&
            $author?->toRow() === $row &&
            $authorRelation->getParentKey() === 1 &&
            $authorRelation->getForeignKeyName() === 'user_id' &&
            $authorRelation->getOwnerKeyName() === 'id' &&
            $authorRelation->getRelationName() === 'author' &&
            $authorRelation->getChild()->getAttribute(#id) === 21 &&
            $authorRelation->getRelated()->getTable() === 'users',
        'Belongs-to resolves an attached author and exposes the relation keys',
    );
    $draftPost = new Models\Posts($db);
    check(
        await $draftPost->author()->getResults() is null,
        'Belongs-to has no result without a foreign key',
    );
    await $db->transaction(async $tx ==> {
        $postInTransaction = await Models\Posts::find(21, $tx);
        invariant(
            $postInTransaction is nonnull,
            'Expected the transaction post',
        );
        $authorInTransaction = await $postInTransaction->author()->getResults();
        check(
            $authorInTransaction?->getConnection() === $tx,
            'Lazy relationships use the attached transaction',
        );
    });
    $postsRelation = $member->posts();
    $unmatchedPosts = (clone $postsRelation)->getQuery()->where(#id, -1);
    $hasMany = await $postsRelation->getResults();
    $unmatched = await $unmatchedPosts->get();
    $titles =
        await $postsRelation->getQuery()->pageAfter(null, 3)->pluck(#title);
    check(
        $postsRelation->getParent()->getAttribute(#id) === 1 &&
            $postsRelation->getLocalKeyName() === 'id' &&
            $postsRelation->getForeignKeyName() === 'user_id' &&
            ($hasMany[0] ?? null)?->getAttribute(#title) === 'First post' &&
            $unmatched === vec[] &&
            $titles === vec['First post'],
        'Has-many retains typed filtering and isolates the cloned query',
    );
    $draftUser = new Models\Users($db);
    $draftPosts = await $draftUser->posts()->getResults();
    $draftTopPost = await $draftUser->topPost()->getResults();
    check(
        $draftPosts === vec[] && $draftTopPost is null,
        'Has-many and has-one short-circuit when the parent key is unset',
    );
    $parents = await (clone $users)->get();
    $parents[] = $draftUser;
    $grouped = await Models\Users::loadPosts($db, $parents);
    check(
        ($grouped[1][0] ?? null)?->toRow() === $postModel->toRow() &&
            ($grouped[2] ?? null) === vec[],
        'Eager-loaded relationships',
    );
    $postChunks = new Vector<int>(vec[]);
    await Models\Posts::query($db)->chunkById(1, async ($chunk, $_) ==> {
        $postChunks->add($chunk[0]->getAttribute(#id));
        return true;
    });
    check(vec($postChunks) === vec[21], 'Post keyset iteration');
    check(
        await Models\Posts::insertMany(vec[], $db) === 0,
        'Empty bulk insert',
    );
    check(
        await Models\Posts::upsert($post, shape('title' => 'Revised'), $db) > 0,
        'Post upsert',
    );
    check(
        await Models\Posts::query($db)->where(#id, 21)
            ->update(shape('rating' => null)) ===
            1,
        'Nullable update',
    );
    check(
        await Models\Posts::query($db)->where(#id, 21)->delete() === 1,
        'Delete post',
    );
    $page = await (clone $users)->orderBy(#id)->paginate(2, 'page', 2);
    $items = $page->items();
    check(
        $page->total() === 3 &&
            $page->lastPage() === 2 &&
            $page->currentPage() === 2 &&
            $page->perPage() === 2 &&
            $page->firstItem() === 3 &&
            $page->lastItem() === 3 &&
            $page->hasPages() &&
            $page->onLastPage() &&
            $page->previousPageUrl() === '/?page=1' &&
            $page->nextPageUrl() is null &&
            $items[0]->getAttribute(#id) === 3 &&
            \spl_object_hash($items[0]->getConnection()) ===
                \spl_object_hash($db) &&
            $items[0]->exists &&
            $items[0]->isClean(),
        'Length-aware pagination exposes metadata and clean attached models',
    );
    $defaultLength = await Models\Users::query($db)->orderBy(#id)->paginate();
    $iterated = vec[];
    foreach ($defaultLength as $model)
        $iterated[] = $model->getAttribute(#id);
    check(
        $defaultLength->perPage() === 15 &&
            $defaultLength->currentPage() === 1 &&
            $defaultLength->path() === '/' &&
            $defaultLength->getPageName() === 'page' &&
            $defaultLength->isNotEmpty() &&
            $defaultLength->count() === 3 &&
            $iterated === vec[1, 2, 3],
        'Length-aware pagination has the standard defaults',
    );
    $givenTotal =
        await Models\Users::query($db)->orderBy(#id)->paginate(2, 'page', 1, 9);
    check(
        $givenTotal->total() === 9 &&
            $givenTotal->count() === 2 &&
            $givenTotal->lastPage() === 5 &&
            Paginator::resolveCurrentPage('other', 3) === 3 &&
            Paginator::resolveCurrentPath('/default') === '/default',
        'An explicit count and resolver fallbacks are preserved',
    );
    $none = Models\Users::query($db)->where(#id, 99);
    $empty = await $none->paginate(2, 'page', 2);
    check(
        $empty->total() === 0 &&
            $empty->lastPage() === 1 &&
            $empty->isEmpty() &&
            $empty->firstItem() is null &&
            $none->toSql()->bindings() === vec[99],
        'Empty length-aware pagination stops after the count',
    );
    Paginator::currentPageResolver((string $name) ==> $name === 'p' ? 2 : 1);
    Paginator::currentPathResolver(() ==> '/users/');
    try {
        $simple = await (clone $users)->orderBy(#id)->simplePaginate(2, 'p');
    } finally {
        Paginator::currentPageResolver(null);
        Paginator::currentPathResolver(null);
    }
    $simplePrevious =
        $simple->appends(dict['sort' => 'id', 'p' => 10])->previousPageUrl();
    $simpleItems = $simple->items();
    check(
        !$simple->hasMorePages() &&
            $simple->count() === 1 &&
            $simple->currentPage() === 2 &&
            $simple->getPageName() === 'p' &&
            $simpleItems[0]->getAttribute(#id) === 3 &&
            $simpleItems[0]->exists &&
            $simplePrevious === '/users?sort=id&p=1' &&
            $simple->nextPageUrl() is null,
        'Simple pagination resolves the named page and builds links with appends',
    );
    $prototype = new Models\Users($db);
    $simpleFirst = await $prototype->setPerPage(1)
        ->newQuery()
        ->orderBy(#id)
        ->simplePaginate();
    check(
        $simpleFirst->perPage() === 1 &&
            $simpleFirst->count() === 1 &&
            $simpleFirst->hasMorePages() &&
            $simpleFirst->nextPageUrl() === '/?page=2',
        'Simple pagination takes one extra row to determine whether a next page exists',
    );
    $noMore = $simpleFirst->withPath('/users?sort=id')->hasMorePagesWhen(false);
    check(
        $noMore->nextPageUrl() is null &&
            $noMore->url(0) === '/users?sort=id&page=1',
        'Simple pagination supports overriding the continuation flag and base path',
    );
    $default = await Models\Users::query($db)->cursorPaginate(2);
    $next = $default->nextCursor();
    check(
        Vec\map($default->items(), $user ==> $user->getAttribute(#id)) ===
            vec[1, 2] &&
            $default->onFirstPage() &&
            $default->hasPages() &&
            $default->isNotEmpty() &&
            $default->previousPageUrl() is null &&
            $default->cursor() is null &&
            $next is nonnull &&
            $next->pointsToNextItems(),
        'Cursor pagination defaults to primary-key ordering',
    );
    $ordered =
        (clone $users)->orderBy(#name)->orderBy(#id, Hacklar\Direction::DESC);
    $first = await (clone $ordered)->cursorPaginate(2, 'position');
    $forward = $first->nextCursor();
    invariant($forward is nonnull, 'Expected a forward cursor');
    check(
        CursorPaginator::resolveCurrentCursor('position', $forward)
            ?->encode() ===
            $forward->encode(),
        'An explicit cursor resolver fallback is preserved',
    );
    $nextLink = $first->withPath('/users')
        ->appends(dict['sort' => 'name', 'position' => 'discard'])
        ->nextPageUrl();
    check(
        $first->path() === '/users' &&
            $first->getCursorName() === 'position' &&
            $first->perPage() === 2 &&
            $first->count() === 2 &&
            $nextLink === '/users?sort=name&position='.$forward->encode(),
        'Cursor links retain the query and custom cursor name',
    );
    CursorPaginator::currentCursorResolver(
        (string $name) ==> $name === 'position' ? $forward : null,
    );
    try {
        $second = await (clone $ordered)->cursorPaginate(2, 'position');
    } finally {
        CursorPaginator::currentCursorResolver(null);
    }
    $backward = $second->previousCursor();
    invariant($backward is nonnull, 'Expected a backward cursor');
    $again = await (clone $ordered)->cursorPaginate(
        2,
        'position',
        $backward->encode(),
    );
    $decoded = Cursor::fromEncoded($backward->encode());
    check(
        $first->previousCursor() is null &&
            $second->onLastPage() &&
            $second->nextCursor() is null &&
            $second->previousPageUrl() is nonnull &&
            $second->count() === 1 &&
            $backward->pointsToPreviousItems() &&
            $decoded?->toArray() === $backward->toArray() &&
            $forward->encode() === $again->nextCursor()?->encode() &&
            $again->onFirstPage() &&
            $again->previousCursor() is null &&
            Vec\map($first->items(), $user ==> $user->toRow()) ===
                Vec\map($again->items(), $user ==> $user->toRow()),
        'Bidirectional compound cursors retain metadata and display order',
    );
    await request_pagination($db);
    $ids = new Vector<int>(vec[]);
    await (clone $users)->orderBy(#name)
        ->chunkById(1, async ($chunk, $_) ==> {
            $ids->add($chunk[0]->getAttribute(#id));
            return true;
        });
    check(
        vec($ids) === vec[1, 2, 3],
        'Keyset iteration takes precedence over prior order',
    );
    $branch = (clone $users)->whereIn(#id, vec[2, 3])
        ->whereBetween(#score, tuple(0, 5))
        ->anyOf(
            $q ==> (clone $q)->whereLike(#name, 'Tw%')->where(#name, 'Three'),
        )
        ->orderBy(#id, Hacklar\Direction::DESC);
    $sql = (clone $branch)->limit(1)->toSql();
    check(
        (clone $sql)->bindings() === vec[2, 3, 0, 5, 'Tw%', 'Three', 1] &&
            Str\contains((clone $sql)->text(), '(`name` LIKE ? OR `name` = ?)'),
        'SQL and bindings',
    );
    check(
        await (clone $branch)->pluck(#id) === vec[3, 2],
        'Typed pluck, grouping and ordering',
    );
    check(await (clone $users)->whereIn(#id, vec[])->count() === 0, 'Empty IN');
    check(
        await (clone $users)->where(#name, "O'Brien")->count() === 1,
        'Quoted string equality',
    );
    check(
        await (clone $users)->where(#bio, null)->count() === 3,
        'NULL equality',
    );
    check(
        await (clone $users)->where(#name, "x' OR 1=1 --")->count() === 0,
        'Bound value',
    );
    check(
        await (clone $users)->where(#name, 'Two', \Hacklar\Comparison::NE)
            ->where(#id, 3, \Hacklar\Comparison::LT)
            ->count() ===
            1,
        'Comparison',
    );
    check(
        await (clone $users)->pageAfter(1, 1)->getSummary() ===
            vec[shape('id' => 2, 'name' => 'Two')],
        'Keyset projection',
    );
    check(
        await (clone $users)->limit(0)->first() is nonnull,
        'First applies its own limit',
    );
    check(
        await (clone $users)->where(#id, 1)->update(shape('score' => 7)) === 1,
        'Update',
    );
    check(
        await Models\Users::upsert($alice, shape('score' => 9), $db) > 0,
        'Upsert',
    );
    check(
        await (clone $users)->where(#score, 9)->pluck(#name) === vec["O'Brien"],
        'Conflict payload',
    );
    try {
        await $db->transaction(async $tx ==> {
            check(
                await Models\Users::query($tx)->delete() === 3,
                'Unfiltered deletes are allowed',
            );
            throw new \DomainException('Restore fixture');
        });
    } catch (\DomainException $_) {
    }
    try {
        await $db->transaction(async $tx ==> {
            await Models\Users::query($tx)->where(#id, 1)
                ->update(shape('name' => 'rolled back'));
            throw new \DomainException('rollback');
        });
        throw new \RuntimeException('Expected rollback');
    } catch (\DomainException $_) {
    }
    check(
        await (clone $users)->where(#id, 1)->pluck(#name) === vec["O'Brien"],
        'Rollback',
    );
    // A caught statement failure does not prevent a successful callback from committing.
    $failed = false;
    try {
        await $db->transaction(async $tx ==> {
            await Models\Users::query($tx)->where(#id, 1)
                ->update(shape('score' => 99));
            try {
                await Models\Users::insert($alice, $tx);
            } catch (\Exception $_) {
            }
        });
    } catch (\Exception $_) {
        $failed = true;
    }
    $afterFailure = await (clone $users)->where(#id, 1)->pluck(#score);
    check(
        !$failed && $afterFailure === vec[99],
        'Caught statement error permits commit',
    );
    await Models\Users::query($db)->where(#id, 1)->update(shape('score' => 9));
    $expired = await $db->transaction(async $tx ==> $tx);
    try {
        await Models\Users::findRow(1, $expired);
        throw new \LogicException(
            'Expected an expired transaction to reject queries',
        );
    } catch (\HH\InvariantException $_) {
    }
    try {
        await Models\Users::insertMany(
            vec[
                shape(
                    'id' => 5,
                    'name' => 'Five',
                    'email' => 'five@example.org',
                ),
                shape(
                    'id' => 6,
                    'name' => 'Six',
                    'email' => 'six@example.org',
                    'score' => 3,
                ),
            ],
            $db,
        );
        throw new \LogicException('Expected bulk field mismatch');
    } catch (\HH\InvariantException $_) {
    }
    check(
        await (clone $users)->count() === 3,
        'Rejected batch must leave no rows',
    );
    // The outside query must queue behind the whole transaction.
    concurrent {
        $affected = await $db->transaction(async $tx ==> {
            $q = Models\Users::query($tx)->where(#id, 2);
            if ($tx->dialect() === Hacklar\Dialect::MYSQL) {
                check(
                    await (clone $q)->lockForUpdate()->first() is nonnull,
                    'Locking read',
                );
            }
            await \HH\Asio\usleep(10000);
            return await (clone $q)->update(shape('score' => 15));
        });
        $scores = await (clone $users)->where(#id, 2)->pluck(#score);
    }
    check(
        $affected === 1 && $scores === vec[15],
        'Transaction isolation on shared connection',
    );
    $large = Str\repeat("a?%b'", 10000);
    $echo = await $db->execute(
        Hacklar\Sql::raw('SELECT ')->then(Hacklar\Sql::value($large))
            ->then(Hacklar\Sql::raw(' AS payload')),
    );
    check(
        ($echo['rows'][0]['payload'] ?? null) === $large,
        'Large bound value round trip',
    );
    if ($db->dialect() === Hacklar\Dialect::MYSQL) {
        $query = $db->execute(Hacklar\Sql::raw('SELECT SLEEP(0.12)'));
        await \HH\Asio\usleep(10000);
        check(
            !\HH\Asio\has_finished($query),
            'Event loop must resume during a MySQL query',
        );
        await $query;
    }
    check(await (clone $users)->where(#id, 3)->delete() === 1, 'Delete');
    $app = \App\application($db);
    $r = await $app->handle(
        new \Illuminate\Http\Request(
            'POST',
            '/users',
            '{"id":4,"name":"Four","email":"four@example.org"}',
            dict['content-type' => 'application/json'],
        ),
    );
    check(
        $r->status === 201 &&
            ($r->headers['X-Content-Type-Options'] ?? null) === 'nosniff',
        'Form and middleware',
    );
    $found =
        await $app->handle(new \Illuminate\Http\Request('GET', '/users/4'));
    check(
        $found->status === 200 && $found->body === $r->body,
        'Typed route model binding',
    );
    foreach (
        vec[
            tuple('GET', '/users/999', '', 404),
            tuple('GET', '/users/no', '', 404),
            tuple('DELETE', '/users', '', 405),
            tuple('POST', '/users', 'invalid', 422),
            tuple('POST', '/users', '{}', 422),
            tuple('GET', '/users', '', 200),
        ] as list($method, $path, $body, $status)
    ) {
        $response = await $app->handle(
            new \Illuminate\Http\Request(
                $method,
                $path,
                $body,
                dict['Accept' => 'application/json'],
            ),
        );
        check(
            $response->status === $status,
            $method.' '.$path.' expected '.(string)$status,
        );
    }
}

async function request_pagination(Hacklar\Executor $db): Awaitable<void> {
    $entered = new \HH\Lib\Ref(0);
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $handler = async $_request ==> {
            $entered->value++;
            while ($entered->value < 2)
                await \HH\Asio\later();
            $page =
                await Models\Users::query($db)->orderBy(#id)->paginate(1, 'p');
            $simple = await Models\Users::query($db)->orderBy(#id)
                ->simplePaginate(1, 'p');
            $cursor =
                await Models\Users::query($db)->cursorPaginate(1, 'position');
            return Response::json(dict[
                'page' => $page->currentPage(),
                'offset_id' => ($page->items()[0] ?? null)?->id,
                'simple_id' => ($simple->items()[0] ?? null)?->id,
                'cursor_id' => ($cursor->items()[0] ?? null)?->id,
                'offset_url' => $page->withQueryString()->url(1),
                'cursor_url' => $cursor->withQueryString()->url(null),
            ]);
        };
        $router->get('/request-pages/left', $handler);
        $router->get('/request-pages/right', $handler);
    })
        ->create();
    $first = (new Cursor(dict['id' => 1]))->encode();
    $second = (new Cursor(dict['id' => 2]))->encode();
    $left = new Request('GET', '/request-pages/left');
    $left->query =
        dict['p' => '2', 'position' => $first, 'filter' => 'left & blue'];
    $right = new Request('GET', '/request-pages/right');
    $right->query =
        dict['p' => '3', 'position' => $second, 'filter' => 'right'];
    concurrent {
        $leftResponse = await $app->handle($left);
        $rightResponse = await $app->handle($right);
    }
    check(
        $leftResponse->status === 200 &&
            $rightResponse->status === 200 &&
            (
                (new \Illuminate\Testing\TestResponse($leftResponse))->json()
                    as dict<_, _>
            ) ===
                dict[
                    'page' => 2,
                    'offset_id' => 2,
                    'simple_id' => 2,
                    'cursor_id' => 2,
                    'offset_url' => '/request-pages/left?position='.
                        $first.
                        '&filter=left%20%26%20blue&p=1',
                    'cursor_url' =>
                        '/request-pages/left?p=2&filter=left%20%26%20blue',
                ] &&
            (
                (new \Illuminate\Testing\TestResponse($rightResponse))->json()
                    as dict<_, _>
            ) ===
                dict[
                    'page' => 3,
                    'offset_id' => 3,
                    'simple_id' => 3,
                    'cursor_id' => 3,
                    'offset_url' => '/request-pages/right?position='.
                        $second.
                        '&filter=right&p=1',
                    'cursor_url' => '/request-pages/right?p=3&filter=right',
                ],
        'Concurrent HTTP pagination keeps the relative path, page, cursor, and filters bound to each request',
    );

    $invalid = new Request('GET', '/request-pages/left');
    $invalid->query = dict['p' => vec['3'], 'position' => 'invalid!'];
    $defaultResponse = await $app->handle($invalid);
    $default = (
        (new \Illuminate\Testing\TestResponse($defaultResponse))->json()
            as dict<_, _>
    );
    check(
        ($default['page'] ?? null) === 1 &&
            ($default['offset_id'] ?? null) === 1 &&
            ($default['cursor_id'] ?? null) === 1,
        'Invalid request page and cursor inputs use the first page',
    );

    Paginator::currentPathResolver(() ==> '/override');
    Paginator::currentPageResolver($_name ==> 2);
    CursorPaginator::currentCursorResolver($_name ==> null);
    Paginator::queryStringResolver(() ==> dict['sort' => 'custom']);
    try {
        $override = (
            (
                new \Illuminate\Testing\TestResponse(await $app->handle($right))
            )->json() as dict<_, _>
        );
        check(
            $override ===
                dict[
                    'page' => 2,
                    'offset_id' => 2,
                    'simple_id' => 2,
                    'cursor_id' => 1,
                    'offset_url' => '/override?sort=custom&p=1',
                    'cursor_url' => '/override?sort=custom',
                ],
            'Custom path, page, cursor and query resolvers take precedence over HTTP defaults',
        );
    } finally {
        Paginator::currentPathResolver(null);
        Paginator::currentPageResolver(null);
        CursorPaginator::currentCursorResolver(null);
        Paginator::queryStringResolver(null);
    }

    check(
        Paginator::resolveCurrentPath('/outside') === '/outside' &&
            Paginator::resolveCurrentPage('p', 5) === 5 &&
            CursorPaginator::resolveCurrentCursor('position') is null &&
            Paginator::resolveQueryString() is null,
        'CLI resolution has no request defaults after HTTP handling',
    );
}

async function morph_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE notes (id BIGINT NOT NULL PRIMARY KEY, body VARCHAR(255) NOT NULL, subject_type VARCHAR(40), subject_id BIGINT, CHECK ((subject_type IS NULL) = (subject_id IS NULL)))',
    ));
    check(
        await Models\Posts::insertMany(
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
            $db,
        ) ===
            3,
        'Insert polymorphic post parents',
    );
    $post = await Models\Posts::find(2, $db);
    $user = await Models\Users::find(2, $db);
    $author = await Models\Users::find(1, $db);
    invariant(
        $post is nonnull && $user is nonnull && $author is nonnull,
        'Morph parents',
    );
    await Models\Posts::insert(
        shape(
            'id' => 23,
            'user_id' => 2,
            'title' => 'Unrated',
            'rating' => null,
        ),
        $db,
    );
    $top_post = await $author->topPost()->getResults();
    $unrated = await $user->topPost()->getResults();
    $top_posts = await Models\Users::loadTopPost($db, vec[$author, $user]);
    check(
        $top_post?->getAttribute(#id) === 22 &&
            ($top_posts[1] ?? null)?->getAttribute(#id) === 22 &&
            $unrated is null &&
            \HH\Lib\C\contains_key($top_posts, 2) &&
            $top_posts[2] is null,
        'One-of-many ignores null rankings and breaks ties by primary key',
    );
    await Models\Posts::query($db)->where(#id, 23)->delete();
    $post_query = Models\Posts::query($db)->where(#user_id, 1);
    check(
        await (clone $post_query)->countDistinct(#rating) === 1,
        'Distinct non-null ratings',
    );
    check(
        (float)(await (clone $post_query)->sum(#rating)) === 9.0,
        'Sum nullable rating',
    );
    check(
        await (clone $post_query)->average(#rating) === 4.5,
        'Average excludes NULL values',
    );
    check(
        await (clone $post_query)->min(#title) === 'Highest rated',
        'Typed textual minimum',
    );
    check(await (clone $post_query)->max(#id) === 22, 'Typed integer maximum');
    $exists = await (clone $post_query)->exists();
    $zero_exists = await (clone $post_query)->limit(0)->exists();
    check($exists && !$zero_exists, 'Existence obeys zero limit');
    $empty_query = (clone $post_query)->where(#id, -1);
    $empty_sum = await (clone $empty_query)->sum(#rating);
    $empty_average = await (clone $empty_query)->average(#rating);
    check(
        $empty_sum === 0 && $empty_average is null,
        'Empty aggregate defaults',
    );
    $stats = await Models\Users::summarizePosts(
        $db,
        vec[$author, $user],
        Models\PostsFields#rating,
        $query ==> (clone $query)->where(#id, 2, \Hacklar\Comparison::GT),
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
        await $post->createNotes(shape('id' => 1, 'body' => 'Post note')) === 1,
        'Create related sets the post alias and key',
    );
    check(
        await $user->createProfileNote(
            shape('id' => 2, 'body' => 'User note'),
        ) ===
            1,
        'Create related sets the member alias and key',
    );
    check(
        await Models\Notes::insertMany(
            vec[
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
            ],
            $db,
        ) ===
            2,
        'Bulk insert notes',
    );
    check(
        await Models\Notes::upsert(
            shape('id' => 4, 'body' => 'Unassigned'),
            shape('body' => 'Revised'),
            $db,
        ) >
            0,
        'Update with note upsert',
    );
    $note = await Models\Notes::find(1, $db);
    invariant($note is nonnull, 'Created note');
    await morph_links($db, $note, $post, $user);
    $parent = await $note->subject();
    check(
        $parent is Models\NotesSubjectPost &&
            $parent->model->toRow() === $post->toRow() &&
            $parent->model->getConnection() === $db,
        'Read typed parent',
    );
    $notes = await Models\Notes::query($db)->get();
    $parents = await Models\Notes::loadSubject($db, $notes);
    $post_parent = $parents[1] ?? null;
    $member_parent = $parents[2] ?? null;
    check(
        $post_parent is Models\NotesSubjectPost &&
            $post_parent->model->toRow() === $post->toRow() &&
            $member_parent is Models\NotesSubjectMember &&
            $member_parent->model->toRow() === $user->toRow() &&
            ($parents[3] ?? null) is null &&
            ($parents[4] ?? null) is null,
        'Batch resolves overlapping keys by alias and leaves missing or empty relations null',
    );
    $query = Models\Notes::query($db)->orderBy(#id);
    check(
        await (clone $query)->hasSubject()->pluck(#id) === vec[1, 2],
        'Filter to notes with existing parents',
    );
    check(
        await (clone $query)->doesntHaveSubject()->pluck(#id) === vec[3, 4],
        'Orphaned and unassigned notes both have missing parents',
    );
    check(
        await (clone $query)->whereSubject($member_parent)->pluck(#id) ===
            vec[2],
        'Match a specific parent and alias',
    );
    check(
        await (clone $query)->whereSubject(null)->pluck(#id) === vec[4],
        'Match unassigned notes',
    );
    check(
        await (clone $query)->whereSubjectPost(
            $parent_query ==>
                $parent_query->where(#title, 'Shared key')->limit(1),
        )
            ->pluck(#id) ===
            vec[1],
        'Filter by typed parent fields with a limited related query',
    );
    $combined = (clone $query)->anyOf(
        $branch ==> $branch
            ->whereSubjectPost($p ==> $p->where(#title, 'No matching post'))
            ->whereSubjectMember($m ==> $m->where(#name, 'Two')),
    );
    check(
        await (clone $combined)->pluck(#id) === vec[2],
        'Combining aliases preserves filters on each branch',
    );
    check(
        await $post->notes()->pluck(#id) === vec[1],
        'Post reverse query filters alias',
    );
    $notes = await Models\Posts::loadNotes($db, vec[$post]);
    $counts = await Models\Posts::countNotes($db, vec[$post]);
    check(
        ($notes[2][0] ?? null)?->getAttribute(#id) === 1 &&
            $counts === dict[2 => 1],
        'Post eager and count filter alias',
    );
    $profile = await $user->profileNote();
    check(
        $profile?->getAttribute(#id) === 2,
        'Member reverse query filters alias',
    );
    $profiles = await Models\Users::loadProfileNote($db, vec[$user]);
    check(
        ($profiles[2] ?? null)?->getAttribute(#id) === 2,
        'One-to-one eager query matches single lookup',
    );
    check(
        await Models\Notes::query($db)->where(#id, 2)
            ->update(Models\Notes::subjectChanges($post_parent)) ===
            1,
        'Associate notes with a new subject',
    );
    check(
        await $post->notes()->orderBy(#id)->pluck(#id) === vec[1, 2],
        'Reassign typed parent',
    );
    check(
        await Models\Notes::query($db)->where(#id, 2)
            ->update(Models\Notes::subjectChanges(null)) ===
            1,
        'Dissociate note',
    );
    $detached = await Models\Notes::find(2, $db);
    invariant($detached is nonnull, 'Dissociated note');
    check(
        await $detached->subject() is null,
        'Detached note resolves no parent',
    );
    check(await $user->profileNote() is null, 'Member relation cleared');
    $ids = new \HH\Lib\Ref(vec[]);
    await Models\Notes::query($db)->chunkById(2, async ($chunk, $_) ==> {
        foreach ($chunk as $note)
            $ids->value[] = $note->getAttribute(#id);
        return true;
    });
    check($ids->value === vec[1, 2, 3, 4], 'All notes in primary-key batches');
    check(
        await Models\Notes::query($db)->where(#id, 0, \Hacklar\Comparison::GT)
            ->delete() ===
            4,
        'Delete notes',
    );
    await json_query_contract($db);
}

async function morph_links(
    \Illuminate\Database\Connection $db,
    Models\Notes $note,
    Models\Posts $post,
    Models\Users $user,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id))',
    ));
    $existing =
        shape('note_id' => 1, 'linked_type' => 'post', 'linked_id' => 2);
    check(
        await Models\NoteLinks::insert($existing, $db) === 1,
        'Insert direct pivot record',
    );
    check(
        await Models\NoteLinks::findRow(1, 'post', 2, $db) === $existing,
        'Find complete pivot key',
    );
    check(
        await Models\NoteLinks::insertMany(
            vec[
                shape(
                    'note_id' => 2,
                    'linked_type' => 'post',
                    'linked_id' => 2,
                ),
            ],
            $db,
        ) ===
            1,
        'Insert pivot records in bulk',
    );
    await $user->linkedNotes()->attach($db, keyset[1]);
    await $post->linkedNotes()->sync($db, keyset[1]);
    check(await $post->linkedNotes()->pluck(#id) === vec[1], 'Read post links');
    $morphLinks = $post->linkedNotes();
    $morphIds = await $morphLinks->pluck(#id);
    check(
        $morphLinks->getMorphType() === 'linked_type' &&
            $morphLinks->getMorphClass() === 'post' &&
            $morphIds === vec[1],
        'Polymorphic pivot relations name their morph column',
    );
    check(
        await $user->linkedNotes()->pluck(#id) === vec[1],
        'Post sync leaves member links with shared key',
    );
    $post_notes = await Models\Posts::loadLinkedNotes($db, vec[$post]);
    $user_notes = await Models\Users::loadLinkedNotes($db, vec[$user]);
    check(
        ($post_notes[2][0] ?? null)?->toRow() === $note->toRow() &&
            ($user_notes[2][0] ?? null)?->toRow() === $note->toRow(),
        'Morph pivot eager loading',
    );
    check(
        await $note->linkedPosts()->pluck(#id) === vec[2],
        'Reverse post links',
    );
    check(
        await $note->linkedMembers()->pluck(#id) === vec[2],
        'Reverse member links',
    );
    $posts = await Models\Notes::loadLinkedPosts($db, vec[$note]);
    $members = await Models\Notes::loadLinkedMembers($db, vec[$note]);
    check(
        ($posts[1][0] ?? null)?->toRow() === $post->toRow() &&
            ($members[1][0] ?? null)?->toRow() === $user->toRow(),
        'Reverse eager loading',
    );
    await $note->linkedPosts()->toggle($db, keyset[2, 21]);
    check(
        await $note->linkedPosts()->pluck(#id) === vec[21],
        'Toggle removes existing and inserts missing links',
    );
    await $note->linkedMembers()->detach($db, keyset[2]);
    check(await $note->linkedMembers()->get() === vec[], 'Reverse detach');
    check(
        await $note->linkedPosts()->pluck(#id) === vec[21],
        'Reverse detach preserves other alias',
    );
}

async function json_query_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $posts = Models\Posts::query($db);
    check(
        await (clone $posts)->where(#id, 2)
            ->update(shape(
                'metadata' =>
                    '{"active":true,"size":3,"codes":["en","de",false,null,3],"some.key":{"flag":null}}',
            )) ===
            1,
        'Store JSON metadata',
    );
    check(
        await (clone $posts)->where(#id, 21)
            ->update(shape(
                'metadata' =>
                    '{"active":false,"size":"3","codes":"en","other":null}',
            )) ===
            1,
        'Store string-typed JSON values',
    );
    $ordered = (clone $posts)->orderBy(#id);
    check(
        await (clone $ordered)->whereJsonEq(#metadata, vec['size'], 3)
            ->pluck(#id) ===
            vec[2],
        'JSON numbers differ from text',
    );
    check(
        await (clone $ordered)->whereJsonEq(#metadata, vec['size'], '3')
            ->pluck(#id) ===
            vec[21],
        'JSON text differs from numbers',
    );
    check(
        await (clone $ordered)->whereJsonEq(#metadata, vec['active'], true)
            ->pluck(#id) ===
            vec[2],
        'JSON booleans compare by type',
    );
    check(
        await (clone $ordered)->whereJsonEq(#metadata, vec['codes', 1], 'de')
            ->pluck(#id) ===
            vec[2],
        'Extract an array member by index',
    );
    check(
        await (clone $ordered)
            ->whereJsonEq(#metadata, vec['some.key', 'flag'], null)
            ->pluck(#id) ===
            vec[2],
        'JSON null differs from a missing key and dots in names remain literal',
    );
    check(
        await (clone $ordered)->whereJsonContainsKey(#metadata, vec['other'])
            ->pluck(#id) ===
            vec[21],
        'Present JSON null counts as a present key',
    );
    check(
        await (clone $ordered)
            ->whereJsonDoesntContainKey(#metadata, vec['other'])
            ->pluck(#id) ===
            vec[2, 22],
        'Detect missing keys in values and SQL NULL columns',
    );
    check(
        await (clone $ordered)->whereJsonContains(
            #metadata,
            vec['codes'],
            vec['en', 'de', false, null, 3],
        )
            ->pluck(#id) ===
            vec[2],
        'Require all scalar values in a JSON array',
    );
    check(
        await (clone $ordered)
            ->whereJsonContains(#metadata, vec['codes'], vec['en'], false)
            ->pluck(#id) ===
            vec[21, 22],
        'Exclude matches without dropping non-arrays or SQL NULL',
    );
    check(
        await (clone $ordered)
            ->whereJsonLength(
                #metadata,
                vec['codes'],
                Hacklar\Comparison::GT,
                1,
            )
            ->pluck(#id) ===
            vec[2],
        'Array length filter',
    );
    check(
        await (clone $ordered)->pluckJson(#metadata, vec['active']) ===
            vec[true, false, null],
        'Projected booleans and absent JSON values retain their native types',
    );
    check(
        await (clone $ordered)->pluckJson(#metadata, vec['codes']) ===
            vec[vec['en', 'de', false, null, 3], 'en', null],
        'Project structured JSON and strings',
    );
    check(
        await (clone $ordered)->whereJsonIn(#metadata, vec['size'], vec[3, '3'])
            ->pluck(#id) ===
            vec[2, 21],
        'Match JSON values from a type-aware list',
    );
    check(
        await (clone $posts)->where(#id, 22)
            ->update(shape('metadata' => '{"size":10}')) ===
            1,
        'Create another numeric JSON sort value',
    );
    check(
        await (clone $posts)->whereJsonIn(#metadata, vec['size'], vec[3, 10])
            ->orderByJson(#metadata, vec['size'], Hacklar\Direction::DESC)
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
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
            '/unused/no-hhvm-worker',
        );
    try {
        await integration($db);
        await morph_contract($db);
        echo (string)$db->dialect()." integration passed\n";
    } finally {
        await $db->close();
    }
}
