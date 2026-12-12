namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, Str, Vec};
use namespace Hacklar;

use type Hacklar\Comparison;
use type Illuminate\Database\DatabaseManager;
use type Illuminate\Support\Facades\DB;

async function query_ids(Models\UsersQuery $query): Awaitable<vec<int>> {
    return Vec\sort(await $query->pluck(#id));
}

async function expect_ids(
    Models\UsersQuery $query,
    vec<int> $expected,
    string $message,
): Awaitable<void> {
    $actual = await query_ids($query);
    invariant(
        $actual === $expected,
        '%s: expected [%s], got [%s]',
        $message,
        Str\join(Vec\map($expected, $id ==> (string)$id), ', '),
        Str\join(Vec\map($actual, $id ==> (string)$id), ', '),
    );
}

<<__EntryPoint>>
async function query_builder_tests(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $db = await (
        $mysql
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(255) NOT NULL, rating DOUBLE, metadata TEXT)',
    ));
    // bio holds timestamps so the date-based wheres have text to compare.
    await Models\Users::insertMany(
        vec[
            shape(
                'id' => 1,
                'name' => 'Ada',
                'email' => 'ada@example.org',
                'bio' => '2024-03-05 10:20:30',
                'score' => 20,
            ),
            shape(
                'id' => 2,
                'name' => 'Bea',
                'email' => 'bea@example.org',
                'bio' => '2099-01-01 00:00:00',
                'score' => 0,
            ),
            shape(
                'id' => 3,
                'name' => 'Cy',
                'email' => 'Cy',
                'bio' => null,
                'score' => 0,
            ),
            shape(
                'id' => 4,
                'name' => 'Dee',
                'email' => 'dee@example.org',
                'bio' => '2000-12-25 08:00:00',
                'score' => 5,
            ),
        ],
        $db,
    );
    $q = () ==> Models\Users::query($db);

    $manager = new DatabaseManager();
    $manager->add('main', $db, null);
    DB::swap($manager);
    try {
        await expect_ids(
            DB::table(#users)->where(#name, 'Ada'),
            vec[1],
            'A table label selects the generated users query',
        );
        invariant(
            await DB::table(#users)->count() === 4,
            'A fresh builder does not inherit the previous filter',
        );
        invariant(
            Str\contains(
                DB::table(#posts, 'p')->toSql()->text(),
                'FROM `posts` AS `p`',
            ),
            'The second argument aliases the selected table',
        );
    } finally {
        DB::clearResolvedInstance();
    }

    // OR follows SQL precedence: a and b or c and d.
    await expect_ids(
        $q()->where(#score, 0)
            ->where(#name, 'Bea')
            ->orWhere(#score, 5)
            ->where(#name, 'Dee'),
        vec[2, 4],
        'orWhere groups AND terms',
    );
    await expect_ids(
        $q()->where(#score, 0)->orWhere(#score, 10, Comparison::GTE),
        vec[1, 2, 3],
        'orWhere with an operator',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereRaw(Hacklar\Sql::raw('score = 5')),
        vec[1, 4],
        'orWhereRaw',
    );
    await expect_ids(
        $q()->whereNested($n ==> $n->where(#id, 1)->orWhere(#id, 2))
            ->where(#score, 0),
        vec[2],
        'whereNested keeps its OR inside',
    );
    await expect_ids(
        $q()->whereNot($n ==> $n->where(#score, 0)),
        vec[1, 4],
        'whereNot',
    );
    await expect_ids(
        $q()->where(#id, 1)
            ->orWhereNot($n ==> $n->where(#score, 5, Comparison::LTE)),
        vec[1],
        'orWhereNot',
    );
    await expect_ids($q()->whereNull(#bio), vec[3], 'whereNull');
    await expect_ids($q()->whereNotNull(#bio), vec[1, 2, 4], 'whereNotNull');
    await expect_ids(
        $q()->where(#id, 1)->orWhereNull(#bio),
        vec[1, 3],
        'orWhereNull',
    );
    await expect_ids(
        $q()->whereNull(#bio)->orWhereNotNull(#bio),
        vec[1, 2, 3, 4],
        'orWhereNotNull',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereIn(#id, vec[3, 4]),
        vec[1, 3, 4],
        'orWhereIn',
    );
    await expect_ids($q()->whereNotIn(#id, vec[1, 2]), vec[3, 4], 'whereNotIn');
    await expect_ids(
        $q()->whereNotIn(#id, vec[]),
        vec[1, 2, 3, 4],
        'an empty whereNotIn excludes nothing',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereNotIn(#score, vec[0, 20]),
        vec[1, 4],
        'orWhereNotIn',
    );
    await expect_ids(
        $q()->where(#id, 2)->orWhereBetween(#score, tuple(4, 6)),
        vec[2, 4],
        'orWhereBetween',
    );
    await expect_ids(
        $q()->whereNotBetween(#score, tuple(1, 10)),
        vec[1, 2, 3],
        'whereNotBetween',
    );
    await expect_ids(
        $q()->where(#id, 4)->orWhereNotBetween(#score, tuple(0, 10)),
        vec[1, 4],
        'orWhereNotBetween',
    );
    await expect_ids(
        $q()->whereBetweenColumns(#id, tuple(#score, #score)),
        vec[],
        'whereBetweenColumns',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereBetweenColumns(#score, tuple(#id, #id)),
        vec[1],
        'orWhereBetweenColumns',
    );
    await expect_ids(
        $q()->whereNotBetweenColumns(#score, tuple(#id, #id)),
        vec[1, 2, 3, 4],
        'whereNotBetweenColumns',
    );
    await expect_ids(
        $q()->where(#id, 2)
            ->orWhereNotBetweenColumns(#id, tuple(#score, #score)),
        vec[1, 2, 3, 4],
        'orWhereNotBetweenColumns',
    );
    await expect_ids(
        $q()->whereValueBetween(3, tuple(#id, #score)),
        vec[1],
        'whereValueBetween',
    );
    await expect_ids(
        $q()->where(#id, 2)->orWhereValueBetween(3, tuple(#id, #score)),
        vec[1, 2],
        'orWhereValueBetween',
    );
    await expect_ids(
        $q()->whereValueNotBetween(3, tuple(#id, #score)),
        vec[2, 3, 4],
        'whereValueNotBetween',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereValueNotBetween(3, tuple(#id, #score)),
        vec[1, 2, 3, 4],
        'orWhereValueNotBetween',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereLike(#name, 'D%'),
        vec[1, 4],
        'orWhereLike',
    );
    await expect_ids(
        $q()->whereNotLike(#email, '%@example.org'),
        vec[3],
        'whereNotLike',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereNotLike(#name, '%e%'),
        vec[1, 3],
        'orWhereNotLike',
    );
    await expect_ids($q()->whereColumn(#name, #email), vec[3], 'whereColumn');
    await expect_ids(
        $q()->where(#id, 1)->orWhereColumn(#score, #id, Comparison::GT),
        vec[1, 4],
        'orWhereColumn',
    );
    await expect_ids(
        $q()->whereNullSafeEquals(#bio, null),
        vec[3],
        'whereNullSafeEquals matches NULL',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereNullSafeEquals(#bio, '2000-12-25 08:00:00'),
        vec[1, 4],
        'orWhereNullSafeEquals',
    );
    await expect_ids(
        $q()->whereAny(vec[#name, #email], 'Cy'),
        vec[3],
        'whereAny',
    );
    await expect_ids(
        $q()->where(#id, 1)
            ->orWhereAny(vec[#name, #email], 'Bea', Comparison::EQ),
        vec[1, 2],
        'orWhereAny',
    );
    await expect_ids(
        $q()->whereAll(vec[#name, #email], 'Cy'),
        vec[3],
        'whereAll',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereAll(vec[#id, #score], 0, Comparison::EQ),
        vec[1],
        'orWhereAll',
    );
    await expect_ids(
        $q()->whereNone(vec[#name, #email], 'Cy'),
        vec[1, 2, 4],
        'whereNone',
    );
    await expect_ids(
        $q()->where(#id, 3)->orWhereNone(vec[#id, #score], 0, Comparison::EQ),
        vec[1, 3, 4],
        'orWhereNone',
    );

    await Models\Posts::insertMany(
        vec[
            shape(
                'id' => 1,
                'user_id' => 1,
                'title' => 'Hello',
                'rating' => null,
                'metadata' => null,
            ),
        ],
        $db,
    );
    $hello = Models\Posts::query($db)->where(#title, 'Hello');
    $missing = Models\Posts::query($db)->where(#title, 'Missing');
    await expect_ids(
        $q()->whereExists($hello)->where(#id, 1),
        vec[1],
        'whereExists',
    );
    await expect_ids(
        $q()->where(#id, 2)->orWhereExists($missing),
        vec[2],
        'orWhereExists',
    );
    await expect_ids(
        $q()->whereNotExists($missing)->where(#id, 4),
        vec[4],
        'whereNotExists',
    );
    await expect_ids(
        $q()->where(#id, 2)->orWhereNotExists($hello),
        vec[2],
        'orWhereNotExists',
    );

    await expect_ids($q()->whereDate(#bio, '2024-03-05'), vec[1], 'whereDate');
    await expect_ids(
        $q()->where(#id, 3)->orWhereDate(#bio, '2024-01-01', Comparison::LT),
        vec[3, 4],
        'orWhereDate',
    );
    await expect_ids($q()->whereTime(#bio, '08:00:00'), vec[4], 'whereTime');
    await expect_ids(
        $q()->where(#id, 3)->orWhereTime(#bio, '10:20:30', Comparison::EQ),
        vec[1, 3],
        'orWhereTime',
    );
    await expect_ids($q()->whereDay(#bio, 5), vec[1], 'whereDay');
    await expect_ids(
        $q()->where(#id, 3)->orWhereDay(#bio, 25, Comparison::EQ),
        vec[3, 4],
        'orWhereDay',
    );
    await expect_ids($q()->whereMonth(#bio, 12), vec[4], 'whereMonth');
    await expect_ids(
        $q()->where(#id, 3)->orWhereMonth(#bio, 3, Comparison::EQ),
        vec[1, 3],
        'orWhereMonth',
    );
    await expect_ids(
        $q()->whereYear(#bio, 2024, Comparison::GTE),
        vec[1, 2],
        'whereYear',
    );
    await expect_ids(
        $q()->where(#id, 3)->orWhereYear(#bio, 2000, Comparison::EQ),
        vec[3, 4],
        'orWhereYear',
    );
    await expect_ids($q()->wherePast(#bio), vec[1, 4], 'wherePast');
    await expect_ids(
        $q()->where(#id, 3)->orWherePast(#bio),
        vec[1, 3, 4],
        'orWherePast',
    );
    await expect_ids($q()->whereNowOrPast(#bio), vec[1, 4], 'whereNowOrPast');
    await expect_ids(
        $q()->where(#id, 3)->orWhereNowOrPast(#bio),
        vec[1, 3, 4],
        'orWhereNowOrPast',
    );
    await expect_ids($q()->whereFuture(#bio), vec[2], 'whereFuture');
    await expect_ids(
        $q()->where(#id, 3)->orWhereFuture(#bio),
        vec[2, 3],
        'orWhereFuture',
    );
    await expect_ids($q()->whereNowOrFuture(#bio), vec[2], 'whereNowOrFuture');
    await expect_ids(
        $q()->where(#id, 3)->orWhereNowOrFuture(#bio),
        vec[2, 3],
        'orWhereNowOrFuture',
    );
    await expect_ids($q()->whereToday(#bio), vec[], 'whereToday');
    await expect_ids(
        $q()->where(#id, 3)->orWhereToday(#bio),
        vec[3],
        'orWhereToday',
    );
    await expect_ids(
        $q()->whereBeforeToday(#bio),
        vec[1, 4],
        'whereBeforeToday',
    );
    await expect_ids(
        $q()->where(#id, 3)->orWhereBeforeToday(#bio),
        vec[1, 3, 4],
        'orWhereBeforeToday',
    );
    await expect_ids($q()->whereAfterToday(#bio), vec[2], 'whereAfterToday');
    await expect_ids(
        $q()->where(#id, 3)->orWhereAfterToday(#bio),
        vec[2, 3],
        'orWhereAfterToday',
    );
    await expect_ids(
        $q()->whereTodayOrBefore(#bio),
        vec[1, 4],
        'whereTodayOrBefore',
    );
    await expect_ids(
        $q()->where(#id, 3)->orWhereTodayOrBefore(#bio),
        vec[1, 3, 4],
        'orWhereTodayOrBefore',
    );
    await expect_ids(
        $q()->whereTodayOrAfter(#bio),
        vec[2],
        'whereTodayOrAfter',
    );
    await expect_ids(
        $q()->where(#id, 3)->orWhereTodayOrAfter(#bio),
        vec[2, 3],
        'orWhereTodayOrAfter',
    );

    // Ordering, limits and paging.
    invariant(
        await $q()->orderByDesc(#id)->pluck(#id) === vec[4, 3, 2, 1],
        'orderByDesc',
    );
    invariant(
        await $q()->latest(#score)->orderBy(#id)->pluck(#id) ===
            vec[1, 4, 2, 3],
        'latest',
    );
    invariant(
        await $q()->oldest(#score)->orderByDesc(#id)->pluck(#id) ===
            vec[3, 2, 4, 1],
        'oldest',
    );
    invariant(
        await $q()->orderByRaw(Hacklar\Sql::raw('score DESC, id ASC'))
            ->pluck(#id) ===
            vec[1, 4, 2, 3],
        'orderByRaw',
    );
    invariant(
        await $q()->orderBy(#name)->reorder()->orderByDesc(#id)->pluck(#id) ===
            vec[4, 3, 2, 1],
        'reorder drops earlier orders',
    );
    invariant(
        await $q()->orderBy(#id)->reorderDesc(#score)->take(1)->pluck(#id) ===
            vec[1],
        'reorderDesc',
    );
    invariant(
        C\count(await $q()->inRandomOrder()->pluck(#id)) === 4,
        'inRandomOrder returns every row',
    );
    if ($mysql) {
        invariant(
            await $q()->inRandomOrder(7)->pluck(#id) ===
                await $q()->inRandomOrder(7)->pluck(#id),
            'a seeded random order repeats',
        );
    }
    invariant(
        await $q()->orderBy(#id)->skip(1)->take(2)->pluck(#id) === vec[2, 3],
        'skip and take',
    );
    invariant(
        await $q()->orderBy(#id)->offset(3)->pluck(#id) === vec[4],
        'an offset without a limit',
    );
    $paged = $q()->orderBy(#id)->forPage(2, 3);
    invariant(
        $paged->getLimit() === 3 && $paged->getOffset() === 3,
        'forPage sets the limit and offset',
    );
    invariant(await $paged->pluck(#id) === vec[4], 'forPage');
    invariant(
        await $q()->orderBy(#name)->forPageAfterId(2, 1, #id)->pluck(#id) ===
            vec[2, 3],
        'forPageAfterId',
    );
    invariant(
        await $q()->forPageAfterId(2, null, #id)->pluck(#id) === vec[1, 2],
        'forPageAfterId without a last id',
    );
    invariant(
        await $q()->forPageBeforeId(2, 4, #id)->pluck(#id) === vec[3, 2],
        'forPageBeforeId',
    );

    // Terminal methods.
    invariant(await $q()->where(#id, 99)->doesntExist(), 'doesntExist');
    invariant(await $q()->avg(#score) === 6.25, 'avg');
    invariant(
        await $q()->orderByDesc(#score)->value(#name) === 'Ada',
        'value reads the first row',
    );
    invariant(
        await $q()->where(#id, 99)->value(#name) is null,
        'value without a row',
    );
    invariant(
        await $q()->distinct()->orderBy(#score)->pluck(#score) ===
            vec[0, 5, 20],
        'distinct',
    );
    invariant(
        await $q()->lock(false)->where(#id, 1)->pluck(#id) === vec[1],
        'a shared lock still reads',
    );
    invariant($q()->getConnection() === $db, 'getConnection');
    invariant(
        $q()->where(#name, 'Ada')->whereIn(#id, vec[1, 2])->getBindings() ===
            vec['Ada', 1, 2],
        'getBindings follows clause order',
    );
    $seen = new \HH\Lib\Ref(0);
    $before = $q()->beforeQuery($b ==> {
        $seen->value++;
        $b->where(#score, 0);
    });
    invariant(
        await query_ids($before) === vec[2, 3] && $seen->value === 1,
        'beforeQuery adjusts the query when it runs',
    );

    await query_builder_round_two($db);
}

async function post_ids(Models\PostsQuery $query): Awaitable<vec<int>> {
    return Vec\sort(await $query->pluck(#id));
}

async function query_builder_round_two(Hacklar\Executor $db): Awaitable<void> {
    $q = () ==> Models\Users::query($db);
    $p = () ==> Models\Posts::query($db);

    await expect_ids(
        $q()->tap($b ==> {
            $b->where(#id, 1);
        }),
        vec[1],
        'tap',
    );
    await expect_ids($q()->pipe($b ==> $b->where(#id, 2)), vec[2], 'pipe');
    $base = $q()->where(#id, 1);
    $copy = $base->clone()->orWhere(#id, 2);
    await expect_ids($base, vec[1], 'clone leaves the original alone');
    await expect_ids($copy, vec[1, 2], 'clone');
    await expect_ids(
        $q()->when(true, ($b, $_) ==> $b->where(#id, 3)),
        vec[3],
        'when',
    );
    await expect_ids(
        $q()->unless(true, ($b, $_) ==> $b->where(#id, 3)),
        vec[1, 2, 3, 4],
        'unless',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereIntegerInRaw(#id, vec[3]),
        vec[1, 3],
        'orWhereIntegerInRaw',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereIntegerNotInRaw(#id, vec[1, 2, 3]),
        vec[1, 4],
        'orWhereIntegerNotInRaw',
    );

    await Models\Posts::insertMany(
        vec[
            shape(
                'id' => 2,
                'user_id' => 1,
                'title' => 'Tagged',
                'rating' => null,
                'metadata' => '{"tags":["a","b"],"meta":{"k":1}}',
            ),
            shape(
                'id' => 3,
                'user_id' => 2,
                'title' => 'Other',
                'rating' => null,
                'metadata' => '{"tags":["c"]}',
            ),
        ],
        $db,
    );
    invariant(
        await post_ids(
            $p()->where(#id, 1)
                ->orWhereJsonContains(#metadata, vec['tags'], vec['c']),
        ) ===
            vec[1, 3],
        'orWhereJsonContains',
    );
    invariant(
        await post_ids(
            $p()->whereNotNull(#metadata)
                ->whereNested(
                    $n ==> $n->where(#id, 2)
                        ->orWhereJsonDoesntContain(
                            #metadata,
                            vec['tags'],
                            vec['a'],
                        ),
                ),
        ) ===
            vec[2, 3],
        'orWhereJsonDoesntContain',
    );
    invariant(
        await post_ids(
            $p()->where(#id, 3)->orWhereJsonContainsKey(#metadata, vec['meta']),
        ) ===
            vec[2, 3],
        'orWhereJsonContainsKey',
    );
    invariant(
        await post_ids(
            $p()->whereNotNull(#metadata)
                ->whereNested(
                    $n ==> $n->where(#id, 2)
                        ->orWhereJsonDoesntContainKey(#metadata, vec['meta']),
                ),
        ) ===
            vec[2, 3],
        'orWhereJsonDoesntContainKey',
    );
    invariant(
        await post_ids(
            $p()->where(#id, 2)
                ->orWhereJsonLength(#metadata, vec['tags'], Comparison::EQ, 1),
        ) ===
            vec[2, 3],
        'orWhereJsonLength',
    );

    invariant(
        await $q()->orderBy(#id)->implode(#name, ',') === 'Ada,Bea,Cy,Dee',
        'implode',
    );
    invariant(
        await $q()->where(#id, 2)->soleValue(#name) === 'Bea',
        'soleValue',
    );
    $multiple = false;
    try {
        await $q()->where(#score, 0)->soleValue(#name);
    } catch (\Illuminate\Database\MultipleRecordsFoundException $_) {
        $multiple = true;
    }
    invariant($multiple, 'soleValue rejects several rows');
    $none = false;
    try {
        await $q()->where(#id, 99)->soleValue(#name);
    } catch (\Illuminate\Database\RecordsNotFoundException $_) {
        $none = true;
    }
    invariant($none, 'soleValue rejects no rows');
    invariant(
        Hacklar\Value::integer(
            await $q()->rawValue(Hacklar\Sql::raw('MAX(score)')),
        ) ===
            20,
        'rawValue',
    );
    invariant(
        !C\is_empty(await $q()->where(#id, 1)->explain()),
        'explain returns the plan',
    );
    invariant(
        Str\contains($q()->where(#name, "O'Hara")->toRawSql(), "'O''Hara'"),
        'toRawSql quotes strings',
    );

    $cloned = new \HH\Lib\Ref(0);
    $q()->onClone($_ ==> {
        $cloned->value++;
    })
        ->clone();
    invariant($cloned->value === 1, 'onClone runs on clone()');
    invariant(
        C\is_empty(
            $q()->setEagerLoads(dict[])
                ->withoutEagerLoad()
                ->withoutEagerLoads()
                ->getEagerLoads(),
        ),
        'eager loads can be read, replaced and cleared',
    );
    invariant($q()->qualifyColumn(#name) === 'users.name', 'qualifyColumn');
    await expect_ids($q()->whereKey(1), vec[1], 'whereKey');
    await expect_ids(
        $q()->where(#id, 1)->orWhereKey(2),
        vec[1, 2],
        'orWhereKey',
    );
    await expect_ids($q()->whereKeyNot(1), vec[2, 3, 4], 'whereKeyNot');
    await expect_ids(
        $q()->where(#id, 1)->orWhereKeyNot(1),
        vec[1, 2, 3, 4],
        'orWhereKeyNot',
    );
    $cy = await $q()->firstWhere(#name, 'Cy', Comparison::EQ);
    invariant($cy is nonnull && $cy->getAttribute(#id) === 3, 'firstWhere');
    $fallback = await $q()->where(#id, 99)
        ->firstOr(async () ==> (await $q()->firstWhere(#id, 1)) as nonnull);
    invariant($fallback->getAttribute(#id) === 1, 'firstOr');
    invariant(
        await $q()->where(#id, 4)->valueOrFail(#name) === 'Dee',
        'valueOrFail',
    );

    $pages = new \HH\Lib\Ref(vec[]);
    invariant(
        await $q()->chunk(3, async ($models, $page) ==> {
            $pages->value[] =
                tuple($page, Vec\map($models, $m ==> $m->getAttribute(#id)));
            return true;
        }),
        'chunk finishes',
    );
    invariant(
        $pages->value === vec[tuple(1, vec[1, 2, 3]), tuple(2, vec[4])],
        'chunk pages by the primary key',
    );
    invariant(
        !await $q()->chunk(1, async ($_, $_) ==> false),
        'a false chunk callback stops',
    );
    invariant(
        await $q()->chunkMap(async $m ==> $m->getAttribute(#id), 3) ===
            vec[1, 2, 3, 4],
        'chunkMap',
    );
    $each = new \HH\Lib\Ref(vec[]);
    $finished = await $q()->each(
        async ($m, $_) ==> {
            $each->value[] = $m->getAttribute(#id);
            return $m->getAttribute(#id) < 2;
        },
        1,
    );
    invariant(!$finished && $each->value === vec[1, 2], 'each stops on false');
    $lazy = vec[];
    foreach ($q()->lazy(3) await as $model)
        $lazy[] = $model->getAttribute(#id);
    invariant($lazy === vec[1, 2, 3, 4], 'lazy');
    $byId = new \HH\Lib\Ref(vec[]);
    invariant(
        await $q()->orderBy(#name)
            ->chunkById(3, async ($models, $page) ==> {
                $byId->value[] = tuple(
                    $page,
                    Vec\map($models, $m ==> $m->getAttribute(#id)),
                );
                return true;
            }),
        'chunkById finishes',
    );
    $desc = new \HH\Lib\Ref(vec[]);
    await $q()->chunkByIdDesc(
        2,
        async ($models, $_) ==> {
            $desc->value[] = Vec\map($models, $m ==> $m->getAttribute(#id));
            return true;
        },
        #id,
        'id',
    );
    $stopped = await $q()->orderedChunkById(
        1,
        async ($_, $_) ==> false,
        #id,
        null,
        false,
    );
    $eachId = new \HH\Lib\Ref(vec[]);
    $eachDone = await $q()->eachById(
        async ($m, $position) ==> {
            $eachId->value[] = tuple($position, $m->getAttribute(#id));
            return true;
        },
        3,
        #id,
        'id',
    );
    invariant(
        $byId->value === vec[tuple(1, vec[1, 2, 3]), tuple(2, vec[4])] &&
            $desc->value === vec[vec[4, 3], vec[2, 1]] &&
            !$stopped &&
            $eachDone &&
            $eachId->value ===
                vec[tuple(0, 1), tuple(1, 2), tuple(2, 3), tuple(3, 4)],
        'chunkById pages after the last id',
    );
    $lazyIds = vec[];
    foreach ($q()->lazyById(3, #id, 'id') await as $model)
        $lazyIds[] = $model->getAttribute(#id);
    foreach ($q()->lazyByIdDesc(3) await as $model)
        $lazyIds[] = $model->getAttribute(#id);
    foreach ($q()->lazyByIdDesc(2, null, 'id') await as $model)
        $lazyIds[] = $model->getAttribute(#id);
    invariant(
        $lazyIds === vec[1, 2, 3, 4, 4, 3, 2, 1, 4, 3, 2, 1],
        'lazyById streams by id',
    );
    $cursor = vec[];
    foreach ($q()->orderByDesc(#id)->cursor() await as $model)
        $cursor[] = $model->getAttribute(#id);
    invariant($cursor === vec[4, 3, 2, 1], 'cursor');

    invariant(
        await $q()->where(#id, 2)->increment(#score, 5) === 1,
        'increment',
    );
    invariant(await $q()->where(#id, 2)->value(#score) === 5, 'increment adds');
    invariant(
        await $q()->where(#id, 2)->decrement(#score, 1) === 1,
        'decrement',
    );
    invariant(
        await $q()->where(#id, 2)->value(#score) === 4,
        'decrement subtracts',
    );
    // Laravel's $extra: other columns the same UPDATE sets.
    invariant(
        await $q()->where(#id, 2)
            ->increment(#score, 1, shape('name' => 'Bee')) ===
            1,
        'increment with extra columns',
    );
    invariant(
        await $q()->where(#id, 2)->value(#name) === 'Bee',
        'increment sets the extra columns',
    );
    await $q()->where(#id, 2)
        ->decrementEach(
            vec[tuple(Models\UsersFields::score, 1)],
            shape('name' => 'Bea'),
        );
    $bea = await $q()->where(#id, 2)->firstOrFail();
    invariant(
        $bea->getAttribute(#name) === 'Bea' && $bea->getAttribute(#score) === 4,
        'decrementEach sets the extra columns',
    );

    // Grouped reads: user 1 has posts 1 and 2, user 2 has post 3.
    $grouped = () ==> $p()->groupBy(#user_id)->orderBy(#user_id);
    $authors = async (Models\PostsQuery $query) ==>
        await $query->pluck(#user_id);
    invariant(await $authors($grouped()) === vec[1, 2], 'groupBy');
    invariant(
        await $authors(
            $p()->groupByRaw(Hacklar\Sql::identifier('user_id'))
                ->orderBy(#user_id),
        ) ===
            vec[1, 2],
        'groupByRaw',
    );
    invariant(
        await $authors(
            $grouped()->havingRaw(Hacklar\Sql::raw('COUNT(*) > 1')),
        ) ===
            vec[1],
        'havingRaw',
    );
    invariant(
        await $authors(
            $grouped()->havingRaw(Hacklar\Sql::raw('COUNT(*) > 5'))
                ->orHavingRaw(Hacklar\Sql::raw('COUNT(*) = 1')),
        ) ===
            vec[2],
        'orHavingRaw',
    );
    invariant(
        await $authors($grouped()->having(#user_id, 2)) === vec[2],
        'having',
    );
    invariant(
        await $authors(
            $grouped()->having(#user_id, 2, Comparison::GT)
                ->orHaving(#user_id, 1, Comparison::EQ),
        ) ===
            vec[1],
        'orHaving',
    );
    invariant(
        await $authors($grouped()->havingBetween(#user_id, tuple(2, 5))) ===
            vec[2],
        'havingBetween',
    );
    invariant(
        await $authors($grouped()->havingNotBetween(#user_id, tuple(2, 5))) ===
            vec[1],
        'havingNotBetween',
    );
    invariant(
        await $authors(
            $grouped()->having(#user_id, 9)
                ->orHavingBetween(#user_id, tuple(1, 1)),
        ) ===
            vec[1],
        'orHavingBetween',
    );
    invariant(
        await $authors(
            $grouped()->having(#user_id, 9)
                ->orHavingNotBetween(#user_id, tuple(1, 1)),
        ) ===
            vec[2],
        'orHavingNotBetween',
    );
    invariant(
        await $authors($grouped()->havingNull(#user_id)) === vec[],
        'havingNull',
    );
    invariant(
        await $authors($grouped()->havingNotNull(#user_id)) === vec[1, 2],
        'havingNotNull',
    );
    invariant(
        await $authors(
            $grouped()->having(#user_id, 1)->orHavingNull(#user_id),
        ) ===
            vec[1],
        'orHavingNull',
    );
    invariant(
        await $authors(
            $grouped()->having(#user_id, 9)->orHavingNotNull(#user_id),
        ) ===
            vec[1, 2],
        'orHavingNotNull',
    );
    invariant(
        await $authors(
            $grouped()->having(#user_id, 9)
                ->havingNested(
                    $n ==> $n->having(#user_id, 1)->orHaving(#user_id, 2),
                    'or',
                ),
        ) ===
            vec[1, 2],
        'havingNested',
    );

    // Index hints compile for MySQL; SQLite only forces one named index.
    $mysql = $db->dialect() === Hacklar\Dialect::MYSQL;
    $hinted = $p()->useIndex('PRIMARY')->toSql()->text();
    invariant(
        $mysql
            ? Str\contains($hinted, 'USE INDEX (`PRIMARY`)')
            : !Str\contains($hinted, 'INDEX'),
        'useIndex',
    );
    $used = await $p()->useIndex('PRIMARY')->count();
    $ignored = await $p()->ignoreIndex('PRIMARY')->count();
    invariant($used === 3 && $ignored === 3, 'hinted reads run');
    $forced = $p()->forceIndex('posts_by_user')->toSql()->text();
    invariant(
        Str\contains(
            $forced,
            $mysql
                ? 'FORCE INDEX (`posts_by_user`)'
                : 'INDEXED BY `posts_by_user`',
        ) &&
            !Str\contains(
                $p()->forceIndex('a, b')->toSql()->text(),
                'INDEXED BY',
            ),
        'forceIndex',
    );
    $timed = await $p()->timeout(5)->timeout(null)->count();
    invariant(
        Str\contains(
            $p()->timeout(5)->toSql()->text(),
            'MAX_EXECUTION_TIME(5000)',
        ) ===
            $mysql &&
            $timed === 3,
        'timeout',
    );
    $rejected = false;
    try {
        $p()->timeout(0)->toSql();
    } catch (\InvalidArgumentException $_) {
        $rejected = true;
    }
    invariant($rejected, 'timeout must be positive');
    invariant(
        await $p()->inOrderOf(#id, vec[3, 1, 2])->pluck(#id) === vec[3, 1, 2],
        'inOrderOf',
    );
    $present = await $p()->existsOr(() ==> 'none');
    $absent = await $p()->where(#id, 99)->existsOr(() ==> 'none');
    invariant($present === true && $absent === 'none', 'existsOr');
    $none = await $p()->where(#id, 99)->doesntExistOr(() ==> 'some');
    $some = await $p()->doesntExistOr(() ==> 'some');
    invariant($none === true && $some === 'some', 'doesntExistOr');

    $overlapB = await post_ids(
        $p()->whereJsonOverlaps(#metadata, vec['tags'], vec['b', 'z']),
    );
    $overlapCA = await post_ids(
        $p()->whereJsonOverlaps(#metadata, vec['tags'], vec['c', 'a']),
    );
    $overlapNone =
        await post_ids($p()->whereJsonOverlaps(#metadata, vec['tags'], vec[]));
    $noOverlap = await post_ids(
        $p()->whereJsonDoesntOverlap(#metadata, vec['tags'], vec['c']),
    );
    $orOverlap = await post_ids(
        $p()->where(#id, 1)
            ->orWhereJsonOverlaps(#metadata, vec['tags'], vec['c']),
    );
    $orNoOverlap = await post_ids(
        $p()->where(#id, 3)
            ->orWhereJsonDoesntOverlap(#metadata, vec['tags'], vec['a']),
    );
    invariant(
        $overlapB === vec[2] &&
            $overlapCA === vec[2, 3] &&
            $overlapNone === vec[] &&
            $noOverlap === vec[1, 2] &&
            $orOverlap === vec[1, 3] &&
            $orNoOverlap === vec[1, 3],
        'whereJsonOverlaps',
    );
    $rows = await post_ids(
        $p()->whereRowValues(
            vec[Models\PostsFields::id, Models\PostsFields::title],
            Comparison::GT,
            vec[1, 'Hello'],
        )
            ->orWhereRowValues(
                vec[Models\PostsFields::id],
                Comparison::EQ,
                vec[1],
            ),
    );
    $mismatched = false;
    try {
        $p()->whereRowValues(
            vec[Models\PostsFields::id],
            Comparison::EQ,
            vec[1, 2],
        );
    } catch (\InvalidArgumentException $_) {
        $mismatched = true;
    }
    invariant(
        $rows === vec[1, 2, 3] && $mismatched,
        'whereRowValues compares rows',
    );
    if ($mysql) {
        $binary = $p()->whereBinary(#title, 'Hello')
            ->orWhereBinary(#title, 'Other')
            ->whereNotBinary(#title, 'x')
            ->orWhereNotBinary(#title, 'y')
            ->toSql()
            ->text();
        invariant(
            Str\contains($binary, '= binary') &&
                Str\contains($binary, '!= binary'),
            'whereBinary',
        );
        $search = $p()->whereFullText(vec[Models\PostsFields::title], 'Tagged')
            ->orWhereFullText(
                vec[Models\PostsFields::title],
                '+Other',
                shape('mode' => 'boolean'),
            )
            ->toSql()
            ->text();
        invariant(
            Str\contains($search, 'MATCH (`posts`.`title`) AGAINST (') &&
                Str\contains($search, 'IN BOOLEAN MODE'),
            'whereFullText',
        );
    } else {
        $unsupported = false;
        try {
            $p()->whereFullText(vec[Models\PostsFields::title], 'Tagged');
        } catch (\RuntimeException $_) {
            $unsupported = true;
        }
        invariant($unsupported, 'SQLite has no full text search');
        $noBinary = false;
        try {
            $p()->whereBinary(#title, 'Hello');
        } catch (\RuntimeException $_) {
            $noBinary = true;
        }
        invariant($noBinary, 'SQLite has no binary comparison');
    }

    // Relations forward typed builder methods and keep their own constraint.
    $ada = (await $q()->firstWhere(#id, 1, Comparison::EQ)) as nonnull;
    invariant(
        await $ada->posts()->count() === 2,
        'a forwarded count keeps the relation constraint',
    );
    invariant(
        await $ada->posts()->orderByDesc(#id)->take(1)->pluck(#id) === vec[2],
        'forwarded order and limit',
    );
    $hello = $ada->posts()->where(#title, 'Hello');
    invariant(
        Vec\map(await $hello->get(), $post ==> $post->getAttribute(#id)) ===
            vec[1],
        'a forwarded where narrows the relation',
    );
    invariant(
        await $ada->posts()
            ->whereJsonContainsKey(#metadata, vec['meta'])
            ->exists(),
        'forwarded JSON where',
    );
    $notHello = await $ada->posts()
        ->whereNot($q ==> $q->where(#title, 'Hello'))
        ->pluck(#id);
    $nested = await $ada->posts()
        ->whereNested(
            $q ==> $q->where(#id, 1)->orWhereNot($n ==> $n->where(#id, 1)),
        )
        ->pluck(#id);
    $grouped = await $ada->posts()
        ->anyOf($q ==> $q->where(#id, 2)->where(#id, 1))
        ->pluck(#id);
    invariant(
        $notHello === vec[2] &&
            Vec\sort($nested) === vec[1, 2] &&
            Vec\sort($grouped) === vec[1, 2],
        'Relations forward group callbacks and keep their constraint',
    );

    await $p()->truncate();
    invariant(await $p()->count() === 0, 'truncate');
}
