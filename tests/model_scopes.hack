namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\Vec;
use namespace Illuminate\Database\Eloquent;
use namespace Hacklar;

use type Illuminate\Database\Eloquent\Attributes\{
    ObservedBy,
    Scope as LocalScope,
    ScopedBy,
};

final class VisibleUserScope
    implements
        Eloquent\Scope<Models\UsersFields, Models\Users, Models\UsersRelations>,
        Hacklar\ModelScopeProvider {
    public static function registration(): Hacklar\ModelScopeRegistration {
        return Hacklar\ModelScopeRegistration::forModel<Models\Users>(
            $model ==> {
                $model::addGlobalScope(new self());
            },
        );
    }

    public function apply(
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
        Models\Users $model,
    ): void {
        invariant(
            $model->getTable() === 'users',
            'The scope receives its model',
        );
        $builder->anyOf(
            $query ==> $query
                ->where(#score, 9, Hacklar\Comparison::GT)
                ->where(#name, 'Special'),
        );
    }
}

final class OtherScopedUser extends Models\Users {}

final class ExtendingUserScope
    implements Hacklar\ScopeExtension<
        Models\UsersFields,
        Models\Users,
        Models\UsersRelations,
    > {
    public function __construct(
        private \HH\Lib\Ref<vec<string>> $trace,
        private Hacklar\QueryMacro<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
            int,
            int,
        > $macro,
    ) {}

    public function apply(
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
        Models\Users $_model,
    ): void {
        $this->trace->value[] = 'apply';
        $builder->where(#id, 1, Hacklar\Comparison::GT);
    }

    public function extend(
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
        Hacklar\ScopedUpdate<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $update,
    ): void {
        $this->trace->value[] = 'extend';
        $builder->macro(
            $this->macro,
            ($query, $minimum) ==> (clone $query)
                ->where(#id, $minimum, Hacklar\Comparison::GT)
                ->count(),
        );
        $builder->afterQuery($_rows ==> {
            $this->trace->value[] = 'observed';
            return null;
        });
        $builder->onDelete($query ==> $update($query, dict['score' => 99]));
    }
}

final class RecentUserScope
    implements
        Eloquent\Scope<Models\UsersFields, Models\Users, Models\UsersRelations>,
        Hacklar\ModelScopeProvider {
    public static int $registrations = 0;

    public static function registration(): Hacklar\ModelScopeRegistration {
        return Hacklar\ModelScopeRegistration::forModel<Models\Users>(
            $model ==> {
                self::$registrations++;
                $model::addGlobalScope(new self());
            },
        );
    }

    public function apply(
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
        Models\Users $_model,
    ): void {
        $builder->where(#id, 4, Hacklar\Comparison::LT);
    }
}

final class ContactableUserScope
    implements
        Eloquent\Scope<Models\UsersFields, Models\Users, Models\UsersRelations>,
        Hacklar\ModelScopeProvider {
    public static function registration(): Hacklar\ModelScopeRegistration {
        return Hacklar\ModelScopeRegistration::forModel<Models\Users>(
            $model ==> {
                $model::addGlobalScope(new self());
            },
        );
    }

    public function apply(
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
        Models\Users $_model,
    ): void {
        $builder->where(#bio, null, Hacklar\Comparison::NE);
    }
}

<<ScopedBy(ContactableUserScope::class)>>
trait ContactableUsers {}

<<ScopedBy(VisibleUserScope::class)>>
abstract class DeclarativelyVisibleUsers extends Models\Users {}

<<ScopedBy(RecentUserScope::class), ObservedBy(ScopedUserObserver::class)>>
final class DeclarativelyScopedUsers extends DeclarativelyVisibleUsers {
    use ContactableUsers;
}

final class ScopedUserObserver implements Hacklar\ModelObserverProvider {
    public static int $registrations = 0;

    public static function registration(): Hacklar\ModelObserverRegistration {
        invariant(
            DeclarativelyScopedUsers::hasGlobalScope(
                (string)(nameof RecentUserScope),
            ),
            'Model boot installs declared global scopes before observers',
        );
        self::$registrations++;
        return Hacklar\ModelObserverRegistration::forModel<
            DeclarativelyScopedUsers,
        >(dict[]);
    }
}

<<ScopedBy(VisibleUserScope::class)>>
final class InvalidScopedPosts extends Models\Posts {}

final class RetriableScopeProvider implements Hacklar\ModelScopeProvider {
    private static bool $failFirst = true;

    public static function registration(): Hacklar\ModelScopeRegistration {
        return Hacklar\ModelScopeRegistration::forModel<Models\Users>(
            $model ==> {
                $model::addGlobalScope('retry', $builder ==> {
                    $builder->where(#id, 1);
                });
                if (self::$failFirst) {
                    self::$failFirst = false;
                    throw
                        new \RuntimeException('Scope registration interrupted');
                }
            },
        );
    }
}

<<ScopedBy(VisibleUserScope::class, RetriableScopeProvider::class)>>
final class RetriableScopedUsers extends Models\Users {}

abstract class LocalScopeUsers extends Models\Users {
    <<LocalScope>>
    protected function contactable(Models\UsersQuery $query): void {
        $query->where(#bio, null, Hacklar\Comparison::NE);
    }

    public static function contactableScope(): (function(
        LocalScopeUsers,
        Models\UsersQuery,
    ): void) {
        return (LocalScopeUsers $model, Models\UsersQuery $query): void ==> {
            $model->contactable($query);
        };
    }

    <<LocalScope>>
    public function selected(
        Models\UsersQuery $query,
        (int, string) $selection,
    ): Models\UsersQuery {
        list($id, $name) = $selection;
        return $query->whereRaw(
            Hacklar\Sql::compare('id', Hacklar\Comparison::EQ, $id)
                ->then(Hacklar\Sql::raw(' OR '))
                ->then(
                    Hacklar\Sql::compare('name', Hacklar\Comparison::EQ, $name),
                ),
        );
    }

    public function scopeBeforeId(Models\UsersQuery $query, int $id): void {
        $query->where(#id, $id, Hacklar\Comparison::LT);
    }
}

final class InheritedLocalScopeUsers extends LocalScopeUsers {}

final class UnmarkedLocalScopeUsers extends LocalScopeUsers {
    <<__Override>>
    protected function contactable(Models\UsersQuery $query): void {
        $query->where(#id, 4);
    }
}

<<__EntryPoint>>
async function model_scope_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    $previousScopes = Models\Users::getAllGlobalScopes();
    try {
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await Models\Users::insertMany(
            vec[
                shape(
                    'id' => 1,
                    'name' => 'Visible',
                    'email' => 'a@example.org',
                    'bio' => 'contact',
                    'score' => 20,
                ),
                shape(
                    'id' => 2,
                    'name' => 'Hidden',
                    'email' => 'b@example.org',
                    'bio' => 'contact',
                    'score' => 0,
                ),
                shape(
                    'id' => 3,
                    'name' => 'Special',
                    'email' => 'c@example.org',
                    'bio' => null,
                    'score' => 0,
                ),
                shape(
                    'id' => 4,
                    'name' => 'Special',
                    'email' => 'd@example.org',
                    'bio' => 'contact',
                    'score' => 0,
                ),
            ],
            $db,
        );
        await declarative_global_scope_reads($db);
        await local_scope_reads($db);
        await declared_local_scope_reads($db);
        await extended_global_scope_operations($db);
        await global_scope_reads($db);
        await global_scope_restoration($db);
        echo "Eloquent query scopes and unscoped restoration passed\n";
    } finally {
        Models\Users::setAllGlobalScopes($previousScopes);
        await $db->close();
    }
}

async function extended_global_scope_operations(
    Hacklar\Executor $db,
): Awaitable<void> {
    $trace = new \HH\Lib\Ref<vec<string>>(vec[]);
    $macro = Hacklar\QueryMacro::make<
        Models\UsersFields,
        Models\Users,
        Models\UsersRelations,
        int,
        int,
    >('countAfterId');
    $scope = new ExtendingUserScope($trace, $macro);
    $registered = OtherScopedUser::getAllGlobalScopes();
    OtherScopedUser::addGlobalScope($scope);
    try {
        $query = OtherScopedUser::query($db)->orderBy(#id);
        invariant(
            $query->hasMacro('countAfterId') && $trace->value === vec['extend'],
            'A scope installs builder operations before applying its condition',
        );
        $selected = await $query->callMacro($macro, 2);
        invariant(
            $selected === 2 && $trace->value === vec['extend', 'apply'],
            'A typed macro runs on the current scoped query',
        );

        $query->afterQuery(async $rows ==> {
            await \HH\Asio\later();
            $trace->value[] = 'transform';
            return Vec\filter($rows, $user ==> $user->id !== 2);
        });
        $models = await $query->get();
        $page = await $query->paginate(2, 'page', 1);
        $none = await (clone $query)->where(#id, 2)->first();
        invariant(
            Vec\map($models, $user ==> $user->id) === vec[3, 4] &&
                Vec\map($page->items(), $user ==> $user->id) === vec[3] &&
                $page->total() === 3 &&
                $none is null &&
                $trace->value ===
                    vec[
                        'extend',
                        'apply',
                        'apply',
                        'observed',
                        'transform',
                        'apply',
                        'observed',
                        'transform',
                        'apply',
                        'observed',
                        'transform',
                    ],
            'Model reads and pagination apply the callback pipeline once and accept empty results',
        );

        $removed = (clone $query)->withoutGlobalScope($scope)->where(#id, 1);
        $retained = await $removed->callMacro($macro, 0);
        $updated = await $removed->delete();
        $row = await Models\Users::findOrFail(1, $db);
        invariant(
            $retained === 1 && $updated === 1 && $row->score === 99,
            'Removing a predicate keeps installed macros and the custom delete operation',
        );
        await $row->update(shape('score' => 20));
    } finally {
        OtherScopedUser::setAllGlobalScopes($registered);
    }
}

async function declarative_global_scope_reads(
    Hacklar\Executor $db,
): Awaitable<void> {
    DeclarativelyScopedUsers::addGlobalScope('application', $builder ==> {
        $builder->where(#id, 0, Hacklar\Comparison::GT);
    });
    $scoped = await DeclarativelyScopedUsers::query($db)->orderBy(#id)
        ->pluck(#id);
    $loaded = new DeclarativelyScopedUsers($db);
    $all = await $loaded->newQueryWithoutScopes()->orderBy(#id)->pluck(#id);
    $withoutTrait = await $loaded
        ->newQueryWithoutScope((string)(nameof ContactableUserScope))
        ->orderBy(#id)
        ->pluck(#id);
    $withoutParent = await DeclarativelyScopedUsers::query($db)
        ->withoutGlobalScope(new VisibleUserScope())
        ->orderBy(#id)
        ->pluck(#id);
    invariant(
        $scoped === vec[1] &&
            $all === vec[1, 2, 3, 4] &&
            $withoutTrait === vec[1, 3] &&
            $withoutParent === vec[1, 2] &&
            RecentUserScope::$registrations === 1 &&
            ScopedUserObserver::$registrations === 1 &&
            Vec\keys($loaded->getGlobalScopes()) ===
                vec[
                    'application',
                    (string)(nameof VisibleUserScope),
                    (string)(nameof RecentUserScope),
                    (string)(nameof ContactableUserScope),
                ] &&
            !Models\Users::hasGlobalScope(new VisibleUserScope()),
        'Declarative scopes boot once in parent, class and trait order and preserve escape hatches',
    );
    try {
        new InvalidScopedPosts($db);
        invariant_violation('A scope cannot register on an unrelated model');
    } catch (\InvalidArgumentException $error) {
        invariant(
            \HH\Lib\Str\contains($error->getMessage(), 'InvalidScopedPosts'),
            'The incompatibility identifies the concrete model',
        );
    }

    invariant(
        RetriableScopedUsers::resolveGlobalScopeAttributes() ===
            vec[VisibleUserScope::class, RetriableScopeProvider::class],
        'The attribute resolves multiple providers in declaration order',
    );
    RetriableScopedUsers::addGlobalScope('application', $builder ==> {
        $builder->where(#id, 4, Hacklar\Comparison::LT);
    });
    try {
        new RetriableScopedUsers($db);
        invariant_violation('The first registration should fail');
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'Scope registration interrupted' &&
                RetriableScopedUsers::hasGlobalScope('application') &&
                !RetriableScopedUsers::hasGlobalScope('retry') &&
                !RetriableScopedUsers::hasGlobalScope(new VisibleUserScope()),
            'A failed declaration restores previously registered application scopes',
        );
    }
    $retried = await RetriableScopedUsers::query($db)->pluck(#id);
    invariant(
        $retried === vec[1] && RetriableScopedUsers::hasGlobalScope('retry'),
        'A failed boot can install all declarations on its next attempt',
    );
}

async function declared_local_scope_reads(
    Hacklar\Executor $db,
): Awaitable<void> {
    $name = 'Special';
    $query = InheritedLocalScopeUsers::query($db)->whereIn(#id, vec[1, 2, 3]);
    $scoped = $query->callNamedScope<LocalScopeUsers>(
        'selected',
        (LocalScopeUsers $model, Models\UsersQuery $builder) ==>
            $model->selected($builder, tuple(1, $name)),
    )
        ->callNamedScope<LocalScopeUsers>(
            'contactable',
            LocalScopeUsers::contactableScope(),
        );
    $result = await $scoped->orderBy(#id)->pluck(#id);
    $legacy =
        InheritedLocalScopeUsers::query($db)->callNamedScope<LocalScopeUsers>(
            'beforeId',
            (LocalScopeUsers $model, Models\UsersQuery $builder) ==>
                $model->scopeBeforeId($builder, 3),
        );
    $legacyIds = await $legacy->orderBy(#id)->pluck(#id);
    invariant(
        $query->hasNamedScope('contactable') &&
            !$query->hasNamedScope('missing') &&
            $scoped === $query &&
            $result === vec[1] &&
            $legacyIds === vec[1, 2],
        'Annotated and legacy scopes preserve model inheritance, typed arguments and SQL predicate grouping',
    );

    foreach (
        vec[Models\Users::query($db), UnmarkedLocalScopeUsers::query($db)] as
            $invalid
    ) {
        invariant(
            !$invalid->hasNamedScope('contactable'),
            'Only annotated methods on the actual model are declared scopes',
        );
        try {
            $invalid->callNamedScope<LocalScopeUsers>(
                'contactable',
                LocalScopeUsers::contactableScope(),
            );
            invariant_violation(
                'A foreign owner or unmarked override cannot run',
            );
        } catch (\InvalidArgumentException $error) {
            invariant(
                \HH\Lib\Str\contains($error->getMessage(), 'contactable'),
                'The error identifies the rejected scope',
            );
        }
        $unfiltered = await $invalid->orderBy(#id)->pluck(#id);
        invariant(
            $unfiltered === vec[1, 2, 3, 4],
            'Rejected methods leave the builder unchanged',
        );
    }
}

async function local_scope_reads(Hacklar\Executor $db): Awaitable<void> {
    $query = Models\Users::query($db)->anyOf(
        $builder ==> $builder->where(#id, 1)->where(#id, 3),
    );
    $scopeWhere = Hacklar\Sql::compare('id', Hacklar\Comparison::EQ, 1)
        ->then(Hacklar\Sql::raw(' OR '))
        ->then(Hacklar\Sql::compare('id', Hacklar\Comparison::EQ, 4));
    $scoped = $query->callScope($builder ==> $builder->whereRaw($scopeWhere));
    $filtered = await $scoped
        ->anyOf($builder ==> $builder->where(#id, 1)->where(#id, 4))
        ->pluck(#id);
    invariant(
        \spl_object_hash($query) === \spl_object_hash($scoped) &&
            $filtered === vec[1],
        'Local scope predicates use their own group between the existing and later OR filters',
    );

    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
    ));
    await Models\Posts::insert(
        shape(
            'id' => 10,
            'user_id' => 4,
            'title' => 'Visible through the scope',
        ),
        $db,
    );

    $name = 'Visible';
    $matches = await Models\Users::query($db)->scopes(
        $builder ==> $builder->whereIn(#id, vec[1, 3, 4]),
        $builder ==> {
            $builder->callScope(
                $nested ==> $nested->anyOf(
                    $alternatives ==>
                        $alternatives->where(#id, 4)->where(#name, $name),
                ),
            )
                ->where(#bio, null, Hacklar\Comparison::NE);
        },
        $builder ==> $builder->with(#posts)
            ->orderBy(#id, Hacklar\Direction::DESC)
            ->limit(2),
    )
        ->get();
    invariant(
        Vec\map($matches, $model ==> $model->id) === vec[4, 1] &&
            $matches[0]->getRelation(#posts)[0]->id === 10 &&
            $matches[1]->getRelation(#posts) === vec[],
        'Nested scopes group alternatives, capture typed arguments, and retain eager loading, ordering, and limits',
    );
}

async function global_scope_reads(Hacklar\Executor $db): Awaitable<void> {
    $visible = new VisibleUserScope();
    $calls = new \HH\Lib\Ref(0);
    $contactable = (
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
    ) ==> {
        $calls->value++;
        $builder->where(#bio, null, Hacklar\Comparison::NE);
    };
    $registered = Models\Users::addGlobalScope($visible);
    Models\Users::addGlobalScopes(dict['contactable' => $contactable]);
    invariant(
        Models\Users::hasGlobalScope($visible) &&
            Models\Users::hasGlobalScope('contactable') &&
            \spl_object_hash($registered) === \spl_object_hash($visible) &&
            !OtherScopedUser::hasGlobalScope($visible),
        'Registrations belong to the concrete model even within the same generated hierarchy',
    );

    $query = Models\Users::query($db)->whereIn(#id, vec[1, 2, 3])->orderBy(#id);
    $scoped = $query->applyScopes();
    $manual = await $scoped->get();
    invariant(
        $calls->value === 1 &&
            Vec\map($manual, $user ==> $user->getAttribute(#id)) === vec[1] &&
            \spl_object_hash($query) !== \spl_object_hash($scoped),
        'Scopes apply to a clone and one execution does not apply them twice',
    );
    $first = await $query->get();
    $second = await $query->get();
    $unscoped = await $query->getModels();
    invariant(
        $calls->value === 3 &&
            Vec\map($first, $user ==> $user->getAttribute(#id)) === vec[1] &&
            Vec\map($second, $user ==> $user->getAttribute(#id)) === vec[1] &&
            Vec\map($unscoped, $user ==> $user->getAttribute(#id)) ===
                vec[1, 2, 3],
        'Scopes preserve the original constraints and getModels uses the current raw query',
    );
    $withoutObject = $query->withoutGlobalScope($visible);
    $objectRemoved = await $withoutObject->pluck(#id);
    invariant(
        $objectRemoved === vec[1, 2] &&
            $withoutObject->removedScopes() === vec[nameof VisibleUserScope],
        'Removing a scope object records its identifier and retains other scopes and user constraints',
    );
    $onlyVisible = await Models\Users::query($db)
        ->withoutGlobalScopesExcept(vec[nameof VisibleUserScope])
        ->orderBy(#id)
        ->pluck(#id);
    $all = await Models\Users::query($db)->withoutGlobalScopes()->count();
    $objectOnly = await Models\Users::query($db)
        ->withoutGlobalScopes(vec['contactable'])
        ->count();
    $other = await OtherScopedUser::query($db)->count();
    invariant(
        $onlyVisible === vec[1, 3, 4] &&
            $all === 4 &&
            $objectOnly === 3 &&
            $other === 4,
        'Builders can remove all or selected scopes without changing the registry',
    );
    $model = new Models\Users($db);
    $withoutContact =
        await $model->newQueryWithoutScope('contactable')->count();
    $withoutRelationships = await $model->newQueryWithoutRelationships()
        ->count();
    $perBuilder =
        $model->newModelQuery()->withGlobalScope('contactable', $contactable);
    $local = await $perBuilder->count();
    $summary = await Models\Users::query($db)->orderBy(#id)->getSummary();
    $sum = await Models\Users::query($db)->sum(#score);
    $hiddenExists = await Models\Users::query($db)->where(#id, 2)->exists();
    invariant(
        $withoutContact === 3 &&
            $withoutRelationships === 2 &&
            $local === 3 &&
            Vec\map($summary, $user ==> $user['id']) === vec[1, 4] &&
            $sum === 20 &&
            !$hiddenExists,
        'Model and per-builder scopes apply to projections, aggregates, and existence checks',
    );
    await global_scope_pagination($db, $calls, $visible);
}

async function global_scope_pagination(
    Hacklar\Executor $db,
    \HH\Lib\Ref<int> $calls,
    VisibleUserScope $visible,
): Awaitable<void> {
    $before = $calls->value;
    $page =
        await Models\Users::query($db)->orderBy(#id)->paginate(1, 'page', 2);
    invariant(
        $calls->value === $before + 1 &&
            $page->total() === 2 &&
            $page->lastPage() === 2 &&
            Vec\map($page->items(), $user ==> $user->getAttribute(#id)) ===
                vec[4],
        'Length-aware pagination reuses one scope application for the total and second page',
    );
    $withoutVisible = await Models\Users::query($db)
        ->withoutGlobalScope($visible)
        ->orderBy(#id)
        ->paginate(1, 'page', 2);
    invariant(
        $calls->value === $before + 2 &&
            $withoutVisible->total() === 3 &&
            Vec\map(
                $withoutVisible->items(),
                $user ==> $user->getAttribute(#id),
            ) ===
                vec[2],
        'Length-aware pagination retains the remaining scopes after removal',
    );

    $contactable = Models\Users::getGlobalScope('contactable');
    invariant($contactable is nonnull, 'Expected the contactable scope');
    $manual = (new Models\Users($db))->newModelQuery()
        ->withGlobalScope('contactable', $contactable)
        ->orderBy(#id);
    $simple = await $manual->simplePaginate(1, 'page', 2);
    $applied = $manual->applyScopes();
    $preApplied = await $applied->simplePaginate(1, 'page', 2);
    invariant(
        $calls->value === $before + 4 &&
            $simple->hasMorePages() &&
            $preApplied->hasMorePages() &&
            Vec\map($simple->items(), $user ==> $user->getAttribute(#id)) ===
                vec[2] &&
            Vec\map(
                $preApplied->items(),
                $user ==> $user->getAttribute(#id),
            ) ===
                vec[2],
        'Simple pagination applies manual scopes exactly once, including pre-applied scopes',
    );

    $scopes = Models\Users::getAllGlobalScopes();
    $sortCalls = new \HH\Lib\Ref(0);
    Models\Users::addGlobalScope('paging-order', (
        Eloquent\Builder<
            Models\UsersFields,
            Models\Users,
            Models\UsersRelations,
        > $builder,
    ) ==> {
        $sortCalls->value++;
        $builder->orderBy(#id, Hacklar\Direction::DESC);
    });
    try {
        $cursorQuery = Models\Users::query($db);
        $first = await $cursorQuery->cursorPaginate(1);
        $next = $first->nextCursor();
        invariant($next is nonnull, 'Expected a second cursor page');
        $second = await $cursorQuery->cursorPaginate(1, 'cursor', $next);
        $withoutSortOrContact = await (clone $cursorQuery)
            ->withoutGlobalScopes(vec['paging-order', 'contactable'])
            ->cursorPaginate(1);
        invariant(
            $calls->value === $before + 6 &&
                $sortCalls->value === 2 &&
                Vec\map($first->items(), $user ==> $user->getAttribute(#id)) ===
                    vec[4] &&
                Vec\map(
                    $second->items(),
                    $user ==> $user->getAttribute(#id),
                ) ===
                    vec[1] &&
                Vec\map(
                    $withoutSortOrContact->items(),
                    $user ==> $user->getAttribute(#id),
                ) ===
                    vec[1] &&
                $second->onLastPage() &&
                $withoutSortOrContact->hasMorePages(),
            'Cursor navigation uses scoped ordering and removes selected scopes without reapplying them',
        );
    } finally {
        Models\Users::setAllGlobalScopes($scopes);
    }
}

async function global_scope_restoration(Hacklar\Executor $db): Awaitable<void> {
    $updated = await Models\Users::query($db)->whereIn(#id, vec[1, 2, 3])
        ->update(shape('score' => 23));
    $deleted =
        await Models\Users::query($db)->whereIn(#id, vec[2, 4])->delete();
    $hidden = (await (new Models\Users($db))->newQueryWithoutScopes()->find(2))
        as nonnull;
    $notFound = await Models\Users::find(2, $db);
    invariant(
        $updated === 1 &&
            $deleted === 1 &&
            $hidden->getAttribute(#score) === 0 &&
            $notFound is null,
        'Bulk writes apply scopes and keep the caller filters',
    );
    $changed = await $hidden->update(shape('name' => 'Still hidden'));
    await $hidden->refresh();
    invariant(
        $changed && $hidden->getAttribute(#name) === 'Still hidden',
        'An attached model can save and refresh without global scopes',
    );
    $codec = Models\Users::jobModel()->required();
    $restored = await $codec->hydrate($db, $codec->encode($hidden));
    $many = await $hidden->newQueryForRestoration(vec[2, 3])
        ->orderBy(#id)
        ->pluck(#id);
    invariant(
        $restored->exists &&
            $restored->getAttribute(#name) === 'Still hidden' &&
            $many === vec[2, 3],
        'Queued identifiers restore hidden models without registering their global scopes',
    );
    $created = await Models\Users::create(
        shape(
            'id' => 5,
            'name' => 'New hidden',
            'email' => 'e@example.org',
        ),
        $db,
    );
    $deletedHidden = await $created->delete();
    $gone = await $created->newQueryForRestoration(5)->exists();
    invariant(
        $deletedHidden === true && !$gone,
        'Hidden records can be created and deleted as attached model instances',
    );
}
