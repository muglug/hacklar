namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\ModelNotFoundException;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBuilderTest.php.
 *
 * Upstream drives a mocked query builder and connection and asserts the
 * calls; here every case runs against the generated DbtEb* fixtures
 * (EloquentBuilderFixtures.hack) over in-memory SQLite and asserts the
 * rows, the query log or the compiled SQL. Hack-forced differences:
 *
 * - Columns and relations are labels, so the string column lists of
 *   find(), first() and get() are not taken; find() takes one typed key
 *   and findMany() a vec of keys.
 * - pluck() returns the column's typed value; there are no get mutators,
 *   so the mutator and date-wrapping pluck cases assert the cast value.
 *
 * Left out:
 * - testFindOrFailMethodWithMany*, testFindOrFailWith(Missing)EnumIds:
 *   findOrFail() takes one typed key; findMany() covers many keys.
 * - testFindOrFailMethodThrowsModelNotFoundExceptionWith(Backed|Unit)Enum:
 *   ModelNotFoundException takes int, float or string ids.
 * - testFindManyMethod's collection argument: keys are a vec.
 * - testQualifyColumnWithTableAlias: from() aliases are not part of the
 *   typed builder; columns qualify with the model's table.
 * - test(ChunkBy|LazyBy)IdUsesTheRawKeyOfCastModels: binary UUID keys
 *   are not a fixture column type.
 * - The compiled SQL differs where the typed grammar does: relation
 *   aggregates and has() count over a derived table of the related query
 *   (so self relations need no laravel_reserved_N alias, and testSelfHas*
 *   assert the rows), whereNot() is NULL-safe, and soft-delete and nested
 *   wheres are grouped as the typed builder compiles them.
 * - whereNot()/orWhereNot() with a column and value, and the array forms:
 *   whereNot() takes a closure; a negated Comparison covers the column form.
 * - testRealNestedWhereWithMultipleScopesAndOneDeadScope,
 *   testRealQueryDynamicScopesWithNamedArguments and the higher-order
 *   orWhere/whereNot scope cases: scopes are not dynamic methods.
 * - testRelationshipEagerLoadProcess's mocked relation calls and
 *   testGetRelationThrowsException: relations are labels checked by the
 *   type checker; the constrained load is asserted by its rows.
 * - test(Has|With*)WithConstraintsAndJoin*, *SubqueryInRelationFromClause,
 *   *WithBindingInSelectSub, testWithAggregateAlias and the *Expression
 *   aggregates: joins, from-clause subqueries and raw expressions are not
 *   part of the typed relation scope.
 * - testWhereAttachedToCollection and whereBelongsTo() with a collection:
 *   the related model is one typed model.
 * - The where(Not)MorphedTo* cases: testWhereMorphedTo, *Null,
 *   testWhereNotMorphedTo and the or* forms are ported in
 *   DatabaseEloquentMorphToTest; the collection, class-name, alias and
 *   per-driver (Postgres, SQL Server) forms take a typed morph target.
 * - testWhereKey(Not)MethodWithString(Zero|Null): keys are typed, so no
 *   string casting happens; whereKey(null) matches nothing.
 * - testOrWhereKeyMethodsHonorWhereKeyOverrides: composite whereKey
 *   overrides are not generated.
 * - testExceptMethodWith(Collection|Array)OfModel: except() is variadic.
 * - test(Latest|Oldest)WithoutColumnWithoutCreatedAt: without a
 *   created_at column the typed builder has no column to order by.
 * - testUpdateWithQualifiedTimestampValue, testUpdateWithAlias*: updates
 *   take the model's typed update shape, not qualified or aliased keys.
 * - testTouchWithMultipleColumns: touch() takes one column label.
 * - testPassthru*: there is no __call passthrough list.
 * - testGlobalMacrosAreCalledOnBuilder, testMissingStaticMacrosThrows*:
 *   macros are PHP magic.
 */
final class DatabaseEloquentBuilderTest extends TestCase {
    private static async function db(): Awaitable<Connection> {
        $db = await eloquent_builder_database();
        await seed_eloquent_builder($db);
        return $db;
    }

    private static function ids(vec<Models\DbtEbUser> $users): vec<int> {
        return Vec\map($users, $user ==> $user->id);
    }

    // The last-id bindings of chunkById's pages, without the page size.
    private static function lastIds(Connection $db): vec<vec<string>> {
        return Vec\map(
            $db->getQueryLog(),
            $entry ==> Vec\map(
                Vec\take($entry['bindings'], C\count($entry['bindings']) - 1),
                $binding ==> (string)$binding,
            ),
        );
    }

    private static function queries(Connection $db): vec<string> {
        return Vec\map($db->getQueryLog(), $entry ==> $entry['query']);
    }

    // Section 1: find, first, qualify, value, chunk, lazy and pluck.

    public async function testFindMethod(): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::query($db)->find(2);
        self::assertSame('otwell', $user?->name);
        self::assertNull(await Models\DbtEbUser::query($db)->find(99));
        self::assertSame(
            'otwell',
            (await Models\DbtEbUser::find(2, $db))?->name,
        );
    }

    public async function testFindSoleMethod(): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::query($db)->findSole(3);
        self::assertSame('abigail', $user->name);
        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> Models\DbtEbUser::query($db)->findSole(99),
        );
    }

    public async function testFindManyMethod(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1, 2],
            self::ids(await Models\DbtEbUser::query($db)->findMany(vec[1, 2])),
        );

        $db->enableQueryLog();
        self::assertSame(
            vec[],
            await Models\DbtEbUser::query($db)->findMany(vec[]),
        );
        self::assertSame(vec[], self::queries($db));
    }

    public async function testFindOrFailMethodThrowsModelNotFoundException(
    ): Awaitable<void> {
        $db = await self::db();
        try {
            await Models\DbtEbUser::query($db)->findOrFail(99);
            self::fail('Expected ModelNotFoundException was not thrown.');
        } catch (ModelNotFoundException $exception) {
            self::assertSame(Models\DbtEbUser::class, $exception->getModel());
            self::assertSame(vec[99], $exception->getIds());
        }
    }

    public async function testFirstOrFailMethodThrowsModelNotFoundException(
    ): Awaitable<void> {
        $db = await self::db();
        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> Models\DbtEbUser::query($db)
                ->where(#name, 'nobody')
                ->firstOrFail(),
        );
    }

    public async function testFindWithMany(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[2, 4],
            self::ids(await Models\DbtEbUser::query($db)->findMany(vec[4, 2])),
        );
    }

    public async function testFirstMethod(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        $user = await Models\DbtEbUser::query($db)->first();
        self::assertSame('taylor', $user?->name);
        self::assertStringEndsWith(' LIMIT ?', self::queries($db)[0]);
    }

    public async function testQualifyColumn(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            'dbt_eb_users.name',
            Models\DbtEbUser::query($db)->qualifyColumn(#name),
        );
    }

    public async function testQualifyColumns(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec['dbt_eb_users.votes', 'dbt_eb_users.name'],
            Models\DbtEbUser::query($db)->qualifyColumns(vec[
                Models\DbtEbUserFields::votes,
                Models\DbtEbUserFields::name,
            ]),
        );
    }

    public async function testGetMethodLoadsModelsAndHydratesEagerRelations(
    ): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->with(#posts)
            ->whereKey(1)
            ->get();
        self::assertTrue($users[0]->relationLoaded(#posts));
        self::assertCount(3, $users[0]->getRelation(#posts));
    }

    public async function testGetMethodDoesntHydrateEagerRelationsWhenNoResultsAreReturned(
    ): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        $users = await Models\DbtEbUser::query($db)
            ->with(#posts)
            ->where(#name, 'nobody')
            ->get();
        self::assertSame(vec[], $users);
        self::assertCount(1, $db->getQueryLog());
    }

    public async function testValueMethodWithModelFound(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            'otwell',
            await Models\DbtEbUser::query($db)->whereKey(2)->value(#name),
        );
    }

    public async function testValueMethodWithModelNotFound(): Awaitable<void> {
        $db = await self::db();
        self::assertNull(
            await Models\DbtEbUser::query($db)->whereKey(99)->value(#name),
        );
    }

    public async function testValueOrFailMethodWithModelFound(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            'otwell',
            await Models\DbtEbUser::query($db)->whereKey(2)->valueOrFail(#name),
        );
    }

    public async function testValueOrFailMethodWithModelNotFoundThrowsModelNotFoundException(
    ): Awaitable<void> {
        $db = await self::db();
        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> Models\DbtEbUser::query($db)
                ->whereKey(99)
                ->valueOrFail(#name),
        );
    }

    private static async function chunks(
        Models\DbtEbUserQuery $query,
        int $count,
        bool $stop = false,
    ): Awaitable<vec<vec<int>>> {
        $chunks = new \HH\Lib\Ref(vec[]);
        await $query->chunk($count, async ($users, $_) ==> {
            $chunks->value[] = self::ids($users);
            return !$stop;
        });
        return $chunks->value;
    }

    public async function testChunkWithLastChunkComplete(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[vec[1, 2], vec[3, 4]],
            await self::chunks(Models\DbtEbUser::query($db)->orderBy(#id), 2),
        );
        self::assertCount(3, $db->getQueryLog());
        self::assertStringEndsWith(
            'ORDER BY `id` ASC LIMIT ? OFFSET ?',
            self::queries($db)[2],
        );
    }

    public async function testChunkWithLastChunkPartial(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[vec[1, 2, 3], vec[4]],
            await self::chunks(Models\DbtEbUser::query($db)->orderBy(#id), 3),
        );
        self::assertCount(2, $db->getQueryLog());
    }

    public async function testChunkCanBeStoppedByReturningFalse(
    ): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[vec[1, 2]],
            await self::chunks(
                Models\DbtEbUser::query($db)->orderBy(#id),
                2,
                true,
            ),
        );
        self::assertCount(1, $db->getQueryLog());
    }

    public async function testChunkWithCountZero(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[],
            await self::chunks(Models\DbtEbUser::query($db)->orderBy(#id), 0),
        );
        self::assertSame(vec[], self::queries($db));
    }

    public async function testChunkHonorsTheQueryOffsetAndLimit(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[vec[2, 3], vec[4]],
            await self::chunks(
                Models\DbtEbUser::query($db)->orderBy(#id)->skip(1)->take(3),
                2,
            ),
        );
    }

    private static async function chunksById(
        Models\DbtEbPostQuery $query,
        int $count,
    ): Awaitable<vec<vec<int>>> {
        $chunks = new \HH\Lib\Ref(vec[]);
        await $query->chunkById(
            $count,
            async ($posts, $_) ==> {
                $chunks->value[] = Vec\map($posts, $post ==> $post->views);
                return true;
            },
            #views,
        );
        return $chunks->value;
    }

    public async function testChunkPaginatesUsingIdWithLastChunkComplete(
    ): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[vec[5, 15], vec[25, 35]],
            await self::chunksById(Models\DbtEbPost::query($db), 2),
        );
        self::assertSame(vec[vec[], vec['15'], vec['35']], self::lastIds($db));
    }

    public async function testChunkPaginatesUsingIdWithLastChunkPartial(
    ): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[vec[5, 15, 25], vec[35]],
            await self::chunksById(Models\DbtEbPost::query($db), 3),
        );
        self::assertSame(vec[vec[], vec['25']], self::lastIds($db));
    }

    public async function testChunkPaginatesUsingIdWithCountZero(
    ): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[],
            await self::chunksById(Models\DbtEbPost::query($db), 0),
        );
        self::assertSame(vec[], self::queries($db));
    }

    private static async function take<T>(
        AsyncGenerator<int, T, void> $models,
        int $limit,
    ): Awaitable<vec<T>> {
        $taken = vec[];
        foreach ($models await as $model) {
            $taken[] = $model;
            if (C\count($taken) === $limit) break;
        }
        return $taken;
    }

    public async function testLazyWithLastChunkComplete(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[1, 2, 3, 4],
            self::ids(await self::take(
                Models\DbtEbUser::query($db)->orderBy(#id)->lazy(2),
                10,
            )),
        );
        self::assertCount(3, $db->getQueryLog());
    }

    public async function testLazyWithLastChunkPartial(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[1, 2, 3, 4],
            self::ids(await self::take(
                Models\DbtEbUser::query($db)->orderBy(#id)->lazy(3),
                10,
            )),
        );
        self::assertCount(2, $db->getQueryLog());
    }

    public async function testLazyIsLazy(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[1, 2],
            self::ids(await self::take(
                Models\DbtEbUser::query($db)->orderBy(#id)->lazy(2),
                2,
            )),
        );
        self::assertCount(1, $db->getQueryLog());
    }

    public async function testLazyRejectsAChunkSizeBelowOne(): Awaitable<void> {
        $db = await self::db();
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> self::take(Models\DbtEbUser::query($db)->lazy(0), 1),
        );
    }

    public async function testLazyByIdWithLastChunkComplete(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertSame(
            vec[5, 15, 25, 35],
            Vec\map(
                await self::take(
                    Models\DbtEbPost::query($db)->lazyById(2, #views),
                    10,
                ),
                $post ==> $post->views,
            ),
        );
        self::assertSame(vec[vec[], vec['15'], vec['35']], self::lastIds($db));
    }

    public async function testLazyByIdWithLastChunkPartial(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertCount(
            4,
            await self::take(
                Models\DbtEbPost::query($db)->lazyById(3, #views),
                10,
            ),
        );
        self::assertSame(vec[vec[], vec['25']], self::lastIds($db));
    }

    public async function testLazyByIdIsLazy(): Awaitable<void> {
        $db = await self::db();
        $db->enableQueryLog();
        self::assertCount(
            2,
            await self::take(
                Models\DbtEbPost::query($db)->lazyById(2, #views),
                2,
            ),
        );
        self::assertSame(vec[vec[]], self::lastIds($db));
    }

    public async function testPluckReturnsTheCastedAttributesOfAModel(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[10, 20, 30, 40],
            await Models\DbtEbUser::query($db)->orderBy(#id)->pluck(#votes),
        );
    }

    public async function testPluckWithoutModelGetterJustReturnsTheAttributesFoundInDatabase(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec['taylor', 'otwell'],
            await Models\DbtEbUser::query($db)
                ->whereKey(1)
                ->orWhereKey(2)
                ->orderBy(#id)
                ->pluck(#name),
        );
    }
    // Section 2: hydration, eager loads, nested wheres and relation wheres.

    public async function testGetModelsProperlyHydratesModels(
    ): Awaitable<void> {
        $db = await self::db();
        $models = await Models\DbtEbUser::query($db)
            ->whereKey(1)
            ->orWhereKey(4)
            ->orderBy(#id)
            ->getModels();
        self::assertContainsOnlyInstancesOf(Models\DbtEbUser::class, $models);
        self::assertSame(
            vec['taylor', 'dayle'],
            Vec\map($models, $model ==> $model->name),
        );
        self::assertSame(40, $models[1]->votes);
        self::assertTrue($models[1]->exists);
    }

    public async function testEagerLoadRelationsCanBeFlushed(
    ): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->with(#posts);
        self::assertSame(vec['posts'], Vec\keys($query->getEagerLoads()));
        $query->withoutEagerLoads();
        self::assertEmpty($query->getEagerLoads());
    }

    public async function testRelationshipEagerLoadProcess(): Awaitable<void> {
        $db = await self::db();
        $constrained = new \HH\Lib\Ref(false);
        $user = await Models\DbtEbUser::query($db)
            ->withEager(
                Models\DbtEbUser::relation(#posts)->constrain($query ==> {
                    $constrained->value = true;
                    $query->where(#views, 10, \Hacklar\Comparison::GT);
                }),
            )
            ->whereKey(1)
            ->firstOrFail();
        self::assertTrue($constrained->value);
        self::assertSame(
            vec[15, 25],
            Vec\map($user->getRelation(#posts), $post ==> $post->views),
        );
    }

    public async function testRelationshipEagerLoadProcessForImplicitlyEmpty(
    ): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->with(#parent)
            ->whereKey(2)
            ->orWhereKey(3)
            ->get();
        self::assertTrue($users[0]->relationLoaded(#parent));
        self::assertNull($users[0]->getRelation(#parent));
        self::assertNull($users[1]->getRelation(#parent));
    }

    public async function testGetRelationProperlySetsNestedRelationships(
    ): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::query($db)
            ->withEager(
                Models\DbtEbUser::relation(#children)->with(
                    Models\DbtEbUser::relation(#parent)->with(
                        Models\DbtEbUser::relation(#posts),
                    ),
                ),
            )
            ->whereKey(1)
            ->firstOrFail();
        $child = $user->getRelation(#children)[0];
        self::assertSame('dayle', $child->name);
        $parent = $child->getRelation(#parent);
        self::assertSame('taylor', $parent?->name);
        self::assertCount(3, $parent?->getRelation(#posts) ?? vec[]);
    }

    public async function testEagerLoadParsingSetsProperRelationships(
    ): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)
            ->with(#posts, #roles)
            ->withEager(
                Models\DbtEbUser::relation(#posts)->with(
                    Models\DbtEbPost::relation(#notes),
                ),
            );
        self::assertSame(
            vec['posts', 'roles'],
            Vec\keys($query->getEagerLoads()),
        );
        self::assertCount(2, $query->getEagerLoads()['posts'] ?? vec[]);

        $user = await $query->whereKey(1)->firstOrFail();
        $first = $user->getRelation(#posts)[0];
        self::assertCount(2, $first->getRelation(#notes));
    }

    public async function testQueryPassThru(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbRole::query($db);
        self::assertTrue(await $query->insert(vec[shape('name' => 'viewer')]));
        self::assertSame(
            1,
            await $query->insertOrIgnore(vec[
                shape('id' => 1, 'name' => 'admin'),
                shape('id' => 9, 'name' => 'guest'),
            ]),
        );
        self::assertSame(
            10,
            await $query->insertGetId(shape('name' => 'owner')),
        );
        self::assertSame(5, await Models\DbtEbRole::query($db)->count());
    }

    public async function testRealNestedWhereWithScopes(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtMoUser::query($db)
            ->where(#id, 1)
            ->whereNested(
                $query ==> $query->where(#id, 9000, \Hacklar\Comparison::LT),
            );
        self::assertStringEndsWith(
            'WHERE `id` = ? AND `id` < ? AND (`deleted_at` IS NULL)',
            $query->toSql()->text(),
        );
        self::assertEquals(vec[1, 9000], $query->getBindings());
    }

    public async function testRealNestedWhereWithScopesMacro(
    ): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtMoUser::query($db)
            ->where(#id, 1)
            ->whereNested(
                $query ==> $query->where(#id, 9000, \Hacklar\Comparison::LT)
                    ->onlyTrashed(),
            )
            ->withTrashed();
        self::assertStringEndsWith(
            'WHERE `id` = ? AND `id` < ? AND `deleted_at` IS NOT NULL',
            $query->toSql()->text(),
        );
    }

    public async function testWhereNotWithClosure(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)
            ->whereNot(
                $query ==> $query->where(#votes, 20, \Hacklar\Comparison::GT),
            );
        self::assertStringEndsWith(
            'WHERE NOT COALESCE(`votes` > ?, 0)',
            $query->toSql()->text(),
        );
        self::assertSame(
            vec[1, 2],
            self::ids(await $query->orderBy(#id)->get()),
        );
    }

    public async function testOrWhereNotWithClosure(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)
            ->where(#name, 'abigail')
            ->orWhereNot(
                $query ==> $query->where(#votes, 20, \Hacklar\Comparison::GT),
            );
        self::assertStringEndsWith(
            'WHERE ((`name` = ?) OR ((NOT COALESCE(`votes` > ?, 0))))',
            $query->toSql()->text(),
        );
        self::assertSame(
            vec[1, 2, 3],
            self::ids(await $query->orderBy(#id)->get()),
        );
    }

    public async function testWhereBelongsTo(): Awaitable<void> {
        $db = await self::db();
        $taylor = await Models\DbtEbUser::findOrFail(1, $db);
        self::assertSame(
            vec[1, 2, 3],
            Vec\map(
                await Models\DbtEbPost::query($db)
                    ->whereBelongsTo($taylor, #user)
                    ->orderBy(#id)
                    ->get(),
                $post ==> $post->id,
            ),
        );
        $abigail = await Models\DbtEbUser::findOrFail(3, $db);
        self::assertSame(
            vec[1, 2, 3, 4],
            Vec\map(
                await Models\DbtEbPost::query($db)
                    ->whereBelongsTo($taylor, #user)
                    ->orWhereBelongsTo($abigail, #user)
                    ->orderBy(#id)
                    ->get(),
                $post ==> $post->id,
            ),
        );
    }

    public async function testWhereAttachedTo(): Awaitable<void> {
        $db = await self::db();
        $editor = await Models\DbtEbRole::findOrFail(2, $db);
        self::assertSame(
            vec[3],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->whereAttachedTo($editor, #roles)
                    ->get(),
            ),
        );
        $admin = await Models\DbtEbRole::findOrFail(1, $db);
        self::assertSame(
            vec[1, 3],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->whereAttachedTo($editor, #roles)
                    ->orWhereAttachedTo($admin, #roles)
                    ->orderBy(#id)
                    ->get(),
            ),
        );
    }

    public async function testDeleteOverride(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db);
        $query->onDelete(async $_ ==> 42);
        self::assertSame(42, await $query->delete());
        self::assertSame(4, await Models\DbtEbUser::query($db)->count());
    }

    // Section 3: withCount, the other aggregates, withExists and has.

    public async function testWithCount(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->withCount(#posts);
        self::assertStringContainsString(
            'WHERE `__hacklar_related`.`user_id` = `dbt_eb_users`.`id`) AS `posts_count`',
            $query->toSql()->text(),
        );
        $users = await $query->orderBy(#id)->get();
        $count = Models\DbtEbUser::relation(#posts)->count();
        self::assertSame(
            vec[3, 0, 1, 0],
            Vec\map($users, $user ==> $user->getAggregate($count)),
        );
    }

    public async function testWithCountAndSelect(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->select(#id)->withCount(#posts);
        self::assertStringStartsWith(
            'SELECT `id`, (SELECT COUNT(*) FROM (SELECT `user_id` FROM `dbt_eb_posts`',
            $query->toSql()->text(),
        );
    }

    public async function testWithCountSecondRelationWithClosure(
    ): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::query($db)
            ->withCount(#roles)
            ->withAggregate(
                Models\DbtEbUser::relation(#posts)->count(
                    null,
                    $query ==>
                        $query->where(#views, 10, \Hacklar\Comparison::GT),
                ),
            )
            ->whereKey(1)
            ->firstOrFail();
        self::assertSame(
            1,
            $user->getAggregate(Models\DbtEbUser::relation(#roles)->count()),
        );
        self::assertSame(
            2,
            $user->getAggregate(Models\DbtEbUser::relation(#posts)->count()),
        );
    }

    public async function testWithCountAndMergedWheres(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)
            ->select(#id)
            ->withAggregate(
                Models\DbtEbUser::relation(#posts)->count(
                    'active_posts_count',
                    $query ==>
                        $query->where(#views, 10, \Hacklar\Comparison::GT),
                ),
            );
        self::assertStringContainsString(
            'WHERE (`views` > ?)) AS `__hacklar_related`',
            $query->toSql()->text(),
        );
        self::assertEquals(vec[10], $query->getBindings());
    }

    public async function testWithCountAndGlobalScope(): Awaitable<void> {
        $db = await self::db();
        Models\DbtEbPost::addGlobalScope('withCount', $query ==> {
            $query->where(#views, 10, \Hacklar\Comparison::GT);
        });
        try {
            $user = await Models\DbtEbUser::query($db)
                ->withCount(#posts)
                ->whereKey(1)
                ->firstOrFail();
            self::assertSame(
                2,
                $user->getAggregate(
                    Models\DbtEbUser::relation(#posts)->count(),
                ),
            );
        } finally {
            Models\DbtEbPost::addGlobalScope('withCount', $_ ==> {});
        }
    }

    public async function testWithMin(): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::query($db)
            ->withMin(#posts, Models\DbtEbPostFields::views)
            ->withMax(#posts, Models\DbtEbPostFields::views)
            ->withSum(#posts, Models\DbtEbPostFields::views)
            ->withAvg(#posts, Models\DbtEbPostFields::views)
            ->whereKey(1)
            ->firstOrFail();
        $posts = Models\DbtEbUser::relation(#posts);
        self::assertSame(
            5,
            $user->getAggregate($posts->min(Models\DbtEbPostFields::views)),
        );
        self::assertSame(
            25,
            $user->getAggregate($posts->max(Models\DbtEbPostFields::views)),
        );
        self::assertEquals(
            45,
            $user->getAggregate($posts->sum(Models\DbtEbPostFields::views)),
        );
        self::assertEquals(
            15.0,
            $user->getAggregate($posts->avg(Models\DbtEbPostFields::views)),
        );
    }

    public async function testWithMinOnBelongsToMany(): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::query($db)
            ->withMin(#roles, Models\DbtEbRoleFields::id)
            ->whereKey(3)
            ->firstOrFail();
        self::assertSame(
            1,
            $user->getAggregate(
                Models\DbtEbUser::relation(#roles)
                    ->min(Models\DbtEbRoleFields::id),
            ),
        );
    }

    public async function testWithMinOnSelfRelated(): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->withMin(#children, Models\DbtEbUserFields::votes)
            ->orderBy(#id)
            ->get();
        $min = Models\DbtEbUser::relation(#children)
            ->min(Models\DbtEbUserFields::votes);
        self::assertSame(
            vec[40, null, null, null],
            Vec\map($users, $user ==> $user->getAggregate($min)),
        );
    }

    public async function testWithCountAndConstraintsAndHaving(
    ): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->where(#votes, 10, \Hacklar\Comparison::GTE)
            ->whereHas(
                #posts,
                $query ==> $query->where(#views, 10, \Hacklar\Comparison::GT),
            )
            ->withCount(#posts)
            ->orderBy(#id)
            ->get();
        self::assertSame(vec[1, 3], self::ids($users));
    }

    public async function testWithCountAndRename(): Awaitable<void> {
        $db = await self::db();
        $count = Models\DbtEbUser::relation(#posts)->count('posts_number');
        $query = Models\DbtEbUser::query($db)->withAggregate($count);
        self::assertStringContainsString(
            ' AS `posts_number`',
            $query->toSql()->text(),
        );
        $user = await $query->whereKey(1)->firstOrFail();
        self::assertSame(3, $user->getAggregate($count));
    }

    public async function testWithCountMultipleAndPartialRename(
    ): Awaitable<void> {
        $db = await self::db();
        $renamed = Models\DbtEbUser::relation(#posts)->count('posts_number');
        $user = await Models\DbtEbUser::query($db)
            ->withAggregate($renamed)
            ->withCount(#roles)
            ->whereKey(3)
            ->firstOrFail();
        self::assertSame(1, $user->getAggregate($renamed));
        self::assertSame(
            2,
            $user->getAggregate(Models\DbtEbUser::relation(#roles)->count()),
        );
    }

    public async function testWithExists(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->withExists(#posts);
        self::assertStringContainsString(
            'EXISTS (SELECT 1 FROM (SELECT `user_id` FROM `dbt_eb_posts`',
            $query->toSql()->text(),
        );
        $exists = Models\DbtEbUser::relation(#posts)->exists();
        self::assertSame(
            vec[true, false, true, false],
            Vec\map(
                await $query->orderBy(#id)->get(),
                $user ==> $user->getAggregate($exists),
            ),
        );
    }

    public async function testWithExistsAndMergedWheres(): Awaitable<void> {
        $db = await self::db();
        $exists = Models\DbtEbUser::relation(#posts)->exists(
            'popular_posts_exists',
            $query ==> $query->where(#views, 30, \Hacklar\Comparison::GT),
        );
        $users = await Models\DbtEbUser::query($db)
            ->withAggregate($exists)
            ->orderBy(#id)
            ->get();
        self::assertSame(
            vec[false, false, true, false],
            Vec\map($users, $user ==> $user->getAggregate($exists)),
        );
    }

    public async function testWithExistsOnBelongsToMany(): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->withExists(#roles)
            ->orderBy(#id)
            ->get();
        $exists = Models\DbtEbUser::relation(#roles)->exists();
        self::assertSame(
            vec[true, false, true, false],
            Vec\map($users, $user ==> $user->getAggregate($exists)),
        );
    }

    public async function testWithExistsOnSelfRelated(): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->withExists(#children, #parent)
            ->orderBy(#id)
            ->get();
        $children = Models\DbtEbUser::relation(#children)->exists();
        $parent = Models\DbtEbUser::relation(#parent)->exists();
        self::assertSame(
            vec[true, false, false, false],
            Vec\map($users, $user ==> $user->getAggregate($children)),
        );
        self::assertSame(
            vec[false, false, false, true],
            Vec\map($users, $user ==> $user->getAggregate($parent)),
        );
    }

    public async function testHasWithConstraintsAndHavingInSubquery(
    ): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->whereHas(
                #posts,
                $query ==> $query->where(#views, 0, \Hacklar\Comparison::GT),
                \Hacklar\Comparison::GTE,
                2,
            )
            ->get();
        self::assertSame(vec[1], self::ids($users));
    }

    public async function testHasWithConstraintsWithOrWhereAndHavingInSubquery(
    ): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->where(#name, 'nobody')
            ->orWhereHas(
                #posts,
                $query ==> $query->where(#title, 'fourth')
                    ->orWhere(#title, 'third'),
            )
            ->orderBy(#id)
            ->get();
        self::assertSame(vec[1, 3], self::ids($users));
    }

    public async function testHasNested(): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->whereHas(#posts, $query ==> $query->has(#notes))
            ->orderBy(#id)
            ->get();
        self::assertSame(vec[1, 3], self::ids($users));

        $users = await Models\DbtEbUser::query($db)
            ->whereHas(
                #posts,
                $query ==> $query->has(#notes, \Hacklar\Comparison::GTE, 2),
            )
            ->get();
        self::assertSame(vec[1], self::ids($users));
    }

    public async function testOrHasNested(): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->has(#roles, \Hacklar\Comparison::GTE, 2)
            ->orWhereHas(
                #posts,
                $query ==> $query->has(#notes, \Hacklar\Comparison::GTE, 2),
            )
            ->orderBy(#id)
            ->get();
        self::assertSame(vec[1, 3], self::ids($users));
    }

    public async function testSelfHasNested(): Awaitable<void> {
        $db = await self::db();
        $users = await Models\DbtEbUser::query($db)
            ->whereHas(#children, $query ==> $query->has(#parent))
            ->get();
        self::assertSame(vec[1], self::ids($users));
    }

    public async function testDoesntHave(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[2, 4],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->doesntHave(#posts)
                    ->orderBy(#id)
                    ->get(),
            ),
        );
    }

    public async function testDoesntHaveNested(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[2, 3, 4],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->whereDoesntHave(
                        #posts,
                        $query ==>
                            $query->has(#notes, \Hacklar\Comparison::GTE, 2),
                    )
                    ->orderBy(#id)
                    ->get(),
            ),
        );
    }

    public async function testOrDoesntHave(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1, 2, 4],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->where(#name, 'taylor')
                    ->orDoesntHave(#posts)
                    ->orderBy(#id)
                    ->get(),
            ),
        );
    }

    public async function testWhereDoesntHave(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[2, 3, 4],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->whereDoesntHave(
                        #posts,
                        $query ==>
                            $query->where(#views, 20, \Hacklar\Comparison::LT),
                    )
                    ->orderBy(#id)
                    ->get(),
            ),
        );
    }

    public async function testOrWhereDoesntHave(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1, 2, 4],
            self::ids(
                await Models\DbtEbUser::query($db)
                    ->where(#name, 'taylor')
                    ->orWhereDoesntHave(
                        #posts,
                        $query ==>
                            $query->where(#views, 30, \Hacklar\Comparison::GT),
                    )
                    ->orderBy(#id)
                    ->get(),
            ),
        );
    }
    // Section 4: keys, except, ordering, writes, clone and pipe.

    private static async function keyed(
        Models\DbtEbUserQuery $query,
    ): Awaitable<vec<int>> {
        return self::ids(await $query->orderBy(#id)->get());
    }

    public async function testWhereKeyMethodWithInt(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1],
            await self::keyed(Models\DbtEbUser::query($db)->whereKey(1)),
        );
        self::assertSame(
            vec[],
            await self::keyed(Models\DbtEbUser::query($db)->whereKey(null)),
        );
    }

    public async function testWhereKeyNotMethodWithInt(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[2, 3, 4],
            await self::keyed(Models\DbtEbUser::query($db)->whereKeyNot(1)),
        );
    }

    public async function testWhereKeyMethodWithModel(): Awaitable<void> {
        $db = await self::db();
        $user = await Models\DbtEbUser::findOrFail(2, $db);
        self::assertSame(
            vec[2],
            await self::keyed(
                Models\DbtEbUser::query($db)->whereKey($user->getKey()),
            ),
        );
    }

    public async function testOrWhereKeyMethodWithInt(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->whereKey(1)->orWhereKey(2);
        self::assertEquals(vec[1, 2], $query->getBindings());
        self::assertSame(vec[1, 2], await self::keyed($query));
    }

    public async function testWhereKeyMethodWithArrayAndCollection(
    ): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->whereKey(vec[1, 2, 3]);
        self::assertStringEndsWith(
            'WHERE `id` IN (?, ?, ?)',
            $query->toSql()->text(),
        );
        self::assertSame(vec[1, 2, 3], await self::keyed($query));
        self::assertSame(
            vec[],
            await self::keyed(Models\DbtEbUser::query($db)->whereKey(vec[])),
        );
    }

    public async function testWhereKeyNotMethodWithArrayAndCollection(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[4],
            await self::keyed(
                Models\DbtEbUser::query($db)->whereKeyNot(vec[1, 2, 3]),
            ),
        );
        self::assertSame(
            vec[1, 2, 3, 4],
            await self::keyed(Models\DbtEbUser::query($db)->whereKeyNot(vec[])),
        );
    }

    public async function testOrWhereKeyMethodWithArray(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1, 2, 3],
            await self::keyed(
                Models\DbtEbUser::query($db)->whereKey(1)
                    ->orWhereKey(vec[2, 3]),
            ),
        );
    }

    public async function testOrWhereKeyNotMethodWithInt(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1, 3, 4],
            await self::keyed(
                Models\DbtEbUser::query($db)->whereKey(1)->orWhereKeyNot(2),
            ),
        );
    }

    public async function testOrWhereKeyNotMethodWithArray(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            vec[1, 4],
            await self::keyed(
                Models\DbtEbUser::query($db)
                    ->whereKey(1)
                    ->orWhereKeyNot(vec[1, 2, 3]),
            ),
        );
    }

    public async function testExceptMethodWithModel(): Awaitable<void> {
        $db = await self::db();
        $taylor = await Models\DbtEbUser::findOrFail(1, $db);
        $otwell = await Models\DbtEbUser::findOrFail(2, $db);
        self::assertSame(
            vec[2, 3, 4],
            await self::keyed(Models\DbtEbUser::query($db)->except($taylor)),
        );
        self::assertSame(
            vec[3, 4],
            await self::keyed(
                Models\DbtEbUser::query($db)->except($taylor, $otwell),
            ),
        );
    }

    public async function testWhereIn(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->whereIn(#votes, vec[20, 40]);
        self::assertStringEndsWith(
            'WHERE `votes` IN (?, ?)',
            $query->toSql()->text(),
        );
        self::assertSame(vec[2, 4], await self::keyed($query));
    }

    public async function testLatestWithoutColumnWithCreatedAt(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertStringEndsWith(
            'ORDER BY `created_at` DESC',
            Models\DbtEbUser::query($db)->latest()->toSql()->text(),
        );
    }

    public async function testLatestWithColumn(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->latest(#votes);
        self::assertStringEndsWith(
            'ORDER BY `votes` DESC',
            $query->toSql()->text(),
        );
        self::assertSame(vec[4, 3, 2, 1], self::ids(await $query->get()));
    }

    public async function testOldestWithoutColumnWithCreatedAt(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertStringEndsWith(
            'ORDER BY `created_at` ASC',
            Models\DbtEbUser::query($db)->oldest()->toSql()->text(),
        );
    }

    public async function testOldestWithColumn(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db)->oldest(#votes);
        self::assertSame(vec[1, 2, 3, 4], self::ids(await $query->get()));
    }

    public async function testUpdate(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            1,
            await Models\DbtEbUser::query($db)
                ->whereKey(1)
                ->update(shape('name' => 'bar')),
        );
        $user = await Models\DbtEbUser::findOrFail(1, $db);
        self::assertSame('bar', $user->name);
        self::assertNotNull($user->updated_at);
    }

    public async function testUpdateWithTimestampValue(): Awaitable<void> {
        $db = await self::db();
        await Models\DbtEbUser::query($db)
            ->whereKey(1)
            ->update(shape('name' => 'bar', 'updated_at' => null));
        self::assertNull(
            (await Models\DbtEbUser::findOrFail(1, $db))->updated_at,
        );
    }

    public async function testUpdateWithoutTimestamp(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            1,
            await Models\DbtEbRole::query($db)
                ->whereKey(1)
                ->update(shape('name' => 'owner')),
        );
        self::assertSame(
            'owner',
            (await Models\DbtEbRole::findOrFail(1, $db))->name,
        );
    }

    public async function testUpsert(): Awaitable<void> {
        $db = await self::db();
        $result = await Models\DbtEbRole::query($db)->upsert(
            vec[
                shape('id' => 1, 'name' => 'root'),
                shape('id' => 5, 'name' => 'guest'),
            ],
            vec[Models\DbtEbRoleFields::id],
        );
        self::assertSame(2, $result);
        self::assertSame(
            vec['root', 'editor', 'guest'],
            await Models\DbtEbRole::query($db)->orderBy(#id)->pluck(#name),
        );
    }

    public async function testTouch(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            2,
            await Models\DbtEbUser::query($db)
                ->whereKey(vec[1, 2])
                ->touch(),
        );
        self::assertSame(
            2,
            await Models\DbtEbUser::query($db)
                ->whereNotNull(#updated_at)
                ->count(),
        );
    }

    public async function testTouchWithCustomColumn(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            2,
            await Models\DbtEbUser::query($db)
                ->whereKey(vec[1, 2])
                ->touch(#created_at),
        );
        self::assertSame(
            vec[1, 2],
            await self::keyed(
                Models\DbtEbUser::query($db)->whereNotNull(#created_at),
            ),
        );
    }

    public async function testTouchWithoutUpdatedAtColumn(): Awaitable<void> {
        $db = await self::db();
        self::assertNull(await Models\DbtEbRole::query($db)->touch());
    }

    public async function testClone(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db);
        $clone = $query->clone()->where(#name, 'taylor');
        self::assertNotSame($query, $clone);
        self::assertEquals(vec[], $query->getBindings());
        self::assertEquals(vec['taylor'], $clone->getBindings());
    }

    public async function testCloneModelMakesAFreshCopyOfTheModel(
    ): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db);
        $calls = new \HH\Lib\Ref(0);
        $cloned = new \HH\Lib\Ref(null);
        $query->onClone($clone ==> {
            $calls->value++;
            $cloned->value = $clone;
        });
        $clone = $query->clone()->where(#name, 'taylor');
        self::assertNotSame($query, $clone);
        self::assertEquals(vec[], $query->getBindings());
        self::assertSame(1, $calls->value);
        self::assertSame($clone, $cloned->value);
    }

    // Hack-only: Laravel's __clone runs the callbacks, so the clone keyword
    // runs them too, on the copy.
    public async function testCloneKeywordRunsOnCloneCallbacks(
    ): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db);
        $cloned = new \HH\Lib\Ref(null);
        $query->onClone($clone ==> {
            $cloned->value = $clone;
        });
        $clone = clone $query;
        $clone->where(#name, 'taylor');
        self::assertNotSame($query, $clone);
        self::assertSame($clone, $cloned->value);
        self::assertEquals(vec[], $query->getBindings());
        self::assertEquals(vec['taylor'], $clone->getBindings());
    }

    public async function testToRawSql(): Awaitable<void> {
        $db = await self::db();
        self::assertStringEndsWith(
            "WHERE `name` = 'foo'",
            Models\DbtEbUser::query($db)->where(#name, 'foo')->toRawSql(),
        );
    }

    public async function testPipeCallback(): Awaitable<void> {
        $db = await self::db();
        $query = Models\DbtEbUser::query($db);
        self::assertSame(5, $query->pipe($_ ==> 5));
        self::assertSame(
            $query,
            $query->pipe($query ==> $query->where(#name, 'taylor')),
        );
        self::assertEquals(vec['taylor'], $query->getBindings());
    }

    public async function testIncrementEachCallsToBaseWithUpdatedAt(
    ): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            1,
            await Models\DbtEbUser::query($db)
                ->whereKey(1)
                ->incrementEach(vec[
                    tuple(Models\DbtEbUserFields::votes, 5),
                    tuple(Models\DbtEbUserFields::balance, 10),
                ]),
        );
        $user = await Models\DbtEbUser::findOrFail(1, $db);
        self::assertSame(15, $user->votes);
        self::assertSame(110, $user->balance);
        self::assertNotNull($user->updated_at);
    }

    public async function testDecrementEachCallsToBaseWithUpdatedAt(
    ): Awaitable<void> {
        $db = await self::db();
        await Models\DbtEbUser::query($db)
            ->whereKey(1)
            ->decrementEach(vec[tuple(Models\DbtEbUserFields::votes, 3)]);
        $user = await Models\DbtEbUser::findOrFail(1, $db);
        self::assertSame(7, $user->votes);
        self::assertNotNull($user->updated_at);
    }

    public async function testIncrementEachWithoutTimestamps(
    ): Awaitable<void> {
        $db = await self::db();
        await Models\DbtEbPost::query($db)->insert(vec[
            shape('id' => 9, 'user_id' => null, 'title' => 'x', 'views' => 1),
        ]);
        self::assertSame(
            1,
            await Models\DbtEbRole::query($db)
                ->whereKey(1)
                ->incrementEach(vec[tuple(Models\DbtEbRoleFields::id, 10)]),
        );
        self::assertNotNull(await Models\DbtEbRole::find(11, $db));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_builder_test(): Awaitable<void> {
    await (new DatabaseEloquentBuilderTest())->run();
}
