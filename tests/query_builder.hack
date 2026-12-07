namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, Str, Vec};
use namespace Hacklar;

use type Hacklar\Comparison;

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
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
    ));
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(255) NOT NULL, rating DOUBLE, metadata TEXT)',
    ));
    // bio holds timestamps so the date-based wheres have text to compare.
    await Models\Users::insertMany($db, vec[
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
    ]);
    $q = () ==> Models\Users::query($db);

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
        $q()->where(#id, 2)->orWhereBetween(#score, 4, 6),
        vec[2, 4],
        'orWhereBetween',
    );
    await expect_ids(
        $q()->whereNotBetween(#score, 1, 10),
        vec[1, 2, 3],
        'whereNotBetween',
    );
    await expect_ids(
        $q()->where(#id, 4)->orWhereNotBetween(#score, 0, 10),
        vec[1, 4],
        'orWhereNotBetween',
    );
    await expect_ids(
        $q()->whereBetweenColumns(#id, #score, #score),
        vec[],
        'whereBetweenColumns',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereBetweenColumns(#score, #id, #id),
        vec[1],
        'orWhereBetweenColumns',
    );
    await expect_ids(
        $q()->whereNotBetweenColumns(#score, #id, #id),
        vec[1, 2, 3, 4],
        'whereNotBetweenColumns',
    );
    await expect_ids(
        $q()->where(#id, 2)->orWhereNotBetweenColumns(#id, #score, #score),
        vec[1, 2, 3, 4],
        'orWhereNotBetweenColumns',
    );
    await expect_ids(
        $q()->whereValueBetween(3, #id, #score),
        vec[1],
        'whereValueBetween',
    );
    await expect_ids(
        $q()->where(#id, 2)->orWhereValueBetween(3, #id, #score),
        vec[1, 2],
        'orWhereValueBetween',
    );
    await expect_ids(
        $q()->whereValueNotBetween(3, #id, #score),
        vec[2, 3, 4],
        'whereValueNotBetween',
    );
    await expect_ids(
        $q()->where(#id, 1)->orWhereValueNotBetween(3, #id, #score),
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

    await Models\Posts::insertMany($db, vec[
        shape(
            'id' => 1,
            'user_id' => 1,
            'title' => 'Hello',
            'rating' => null,
            'metadata' => null,
        ),
    ]);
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
}
