namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, Str, Vec};
use namespace Hacklar;
use type Illuminate\Database\Eloquent\Relations\Relation;

<<__EntryPoint>>
async function model_relationship_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    try {
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        $owner = await Models\Users::create(
            shape(
                'id' => 1,
                'name' => 'Ada',
                'email' => 'related@example.test',
            ),
            $db,
        );
        $post = await Models\Posts::create(
            shape(
                'id' => 1,
                'user_id' => 1,
                'title' => 'First',
                'rating' => 1.0,
            ),
            $db,
        );
        $orphan = await Models\Posts::create(
            shape(
                'id' => 2,
                'user_id' => 99,
                'title' => 'Unmatched',
            ),
            $db,
        );

        // Child route binding resolves through the relation's query.
        invariant(
            (await $owner->resolveChildRouteBinding($owner->posts(), '1', null))
                ?->id ===
                1,
            'A child route value binds the related model by its route key',
        );
        invariant(
            (await $owner->resolveChildRouteBinding($owner->posts(), 2, null))
                is null,
            'Another parent\'s model is not bound as a child',
        );
        invariant(
            (
                await $owner->resolveChildRouteBinding(
                    $owner->posts(),
                    'First',
                    'title',
                )
            )?->id ===
                1,
            'A child route value binds by the given field',
        );
        invariant(
            (
                await $owner->resolveSoftDeletableChildRouteBinding(
                    $owner->posts(),
                    1,
                    null,
                )
            )?->id ===
                1,
            'The soft-deletable child binding also binds',
        );
        invariant(
            (
                await $owner->resolveChildRouteBinding(
                    $owner->posts(),
                    vec[1],
                    null,
                )
            ) is null,
            'A value that is not a scalar binds nothing',
        );

        invariant(
            !$post->relationLoaded(#author),
            'A new instance has an empty cache',
        );
        $ada = await $post->getRelationValue(#author);
        invariant(
            $ada?->name === 'Ada' && $post->getRelation(#author) === $ada,
            'Lazy loading caches the typed attached model',
        );
        await Models\Users::query($db)->where(#id, 1)
            ->update(shape('name' => 'Bea'));
        invariant(
            (await $post->getRelationValue(#author)) === $ada,
            'Lazy access reuses the cached relation after a database change',
        );
        $reloaded = await $post->load(#author);
        invariant(
            \spl_object_hash($reloaded) === \spl_object_hash($post) &&
                $post->getRelation(#author)?->name === 'Bea',
            'Explicit load refreshes the relation on the same instance',
        );

        invariant(
            (await $orphan->getRelationValue(#author)) is null &&
                $orphan->relationLoaded(#author) &&
                C\contains_key($orphan->getRelations(), 'author'),
            'A missing belongs-to row is a loaded null',
        );
        $post->setRelation(#author, null);
        await $post->loadMissing(#author);
        invariant(
            $post->getRelation(#author) is null,
            'Load-missing preserves a cached null even when a related row exists',
        );
        $post->unsetRelation(#author);
        invariant(
            !$post->relationLoaded(#author),
            'Unset evicts a single relation',
        );
        await $post->loadMissing(#author);
        invariant(
            $post->getRelation(#author)?->name === 'Bea',
            'Missing is reloaded',
        );

        $owner->setRelation(#posts, vec[]);
        $loaded = await $owner->loadMissing(#posts, #topPost);
        invariant(
            \spl_object_hash($loaded) === \spl_object_hash($owner) &&
                $owner->getRelation(#posts) === vec[] &&
                $owner->getRelation(#topPost)?->id === 1,
            'Load-missing preserves an empty to-many cache and loads a missing to-one relation',
        );
        await $owner->load(#posts);
        invariant(
            C\count($owner->getRelation(#posts)) === 1,
            'Explicit load replaces a cached collection with matching attached models',
        );
        $new = new Models\Users($db);
        await $new->load(#posts, #topPost);
        invariant(
            $new->getRelation(#posts) === vec[] &&
                $new->getRelation(#topPost) is null,
            'Eager loading handles a model whose local key is unset',
        );

        $copy = $owner->withoutRelations();
        invariant(
            \spl_object_hash($copy) !== \spl_object_hash($owner) &&
                $copy->id === $owner->id &&
                $copy->getRelations() === dict[] &&
                $owner->relationLoaded(#posts) &&
                $owner->relationLoaded(#topPost),
            'Without-relations clears only the returned model copy',
        );
        $fresh = await $owner->fresh();
        invariant(
            $fresh is nonnull && $fresh->getRelations() === dict[],
            'Hydration starts with an empty relation cache',
        );

        await Models\Posts::insert(
            shape(
                'id' => 3,
                'user_id' => 1,
                'title' => 'Highest rated',
                'rating' => 5.0,
            ),
            $db,
        );
        $owner->unsetRelation(#posts);
        $refreshed = await $owner->refresh();
        invariant(
            \spl_object_hash($refreshed) === \spl_object_hash($owner) &&
                $owner->name === 'Bea' &&
                $owner->getRelation(#topPost)?->id === 3 &&
                !$owner->relationLoaded(#posts),
            'Refresh updates attributes and re-eager-loads only cached relationships',
        );
        invariant(
            C\count(await $owner->getRelationValue(#posts)) === 2,
            'A lazy to-many result contains the matching attached models',
        );
        $owner->unsetRelations();
        invariant(
            $owner->getRelations() === dict[],
            'Unset-relations empties the cache',
        );
        await builder_relationship_loads($db);
        await nested_builder_relationship_loads($db);
        model_relation_array_cycles($db);
        await nested_instance_relationship_loads($db);
        await nested_missing_load_preserves_concurrent_cache($db);
        await polymorphic_relationship_loads($db);
        relation_morph_map();
        await has_many_relation_writes($db, $owner);
        belongs_to_relation_writes($db, $owner);
        echo "model relationships ok\n";
    } finally {
        await $db->close();
    }
}

function relation_morph_map(): void {
    Relation::morphMap(dict['user' => Models\Users::class]);
    $merged = Relation::morphMap(dict['post' => Models\Posts::class]);
    invariant(
        C\count($merged) === 2 &&
            Relation::getMorphedModel('post') === nameof Models\Posts &&
            Relation::getMorphedModel('none') is null &&
            Relation::getMorphAlias(Models\Users::class) === 'user' &&
            Relation::getMorphAlias(Models\Notes::class) ===
                nameof Models\Notes &&
            !Relation::requiresMorphMap(),
        'The morph map maps aliases to classes',
    );
    $enforced =
        Relation::enforceMorphMap(dict['user' => Models\Users::class], false);
    $missing = false;
    try {
        Relation::getMorphAlias(Models\Posts::class);
    } catch (\Illuminate\Database\ClassMorphViolationException $_) {
        $missing = true;
    }
    invariant(
        Relation::requiresMorphMap() && $missing && C\count($enforced) === 1,
        'An enforced morph map rejects unmapped classes',
    );
    Relation::requireMorphMap(false);
    Relation::morphMap(dict[], false);
}

async function has_many_relation_writes(
    Hacklar\Executor $db,
    Models\Users $owner,
): Awaitable<void> {
    $relation = $owner->posts();
    invariant(
        $relation->getQualifiedForeignKeyName() === 'posts.user_id' &&
            $relation->getExistenceCompareKey() === 'posts.user_id' &&
            $relation->getQualifiedParentKeyName() === 'users.id',
        'Has-many key names are qualified by table',
    );
    $eager = await $relation->getEager();
    $all = await $relation->get();
    $first = $relation->getRelationCountHash();
    $same = $relation->getRelationCountHash(false);
    invariant(
        !$relation->getModel()->exists &&
            $relation->getBaseQuery() === $relation->getQuery() &&
            $relation->getRelationQuery() === $relation->getQuery() &&
            $relation->toBase() !== $relation->getQuery() &&
            C\count($eager) === C\count($all) &&
            Str\starts_with($first, 'laravel_reserved_') &&
            $same === $first,
        'Relation query accessors',
    );
    $made = $relation->make(shape('id' => 10, 'title' => 'Made'));
    invariant(
        $made->user_id === 1 && !$made->exists,
        'Make fills the foreign key without saving',
    );
    $created = await $relation->create(shape('id' => 11, 'title' => 'Created'));
    $many = await $relation->createMany(vec[
        shape('id' => 12, 'title' => 'Many one'),
        shape('id' => 13, 'title' => 'Many two'),
    ]);
    $unsaved = $relation->makeMany(vec[shape('id' => 14, 'title' => 'Later')]);
    $saved = await $relation->saveMany($unsaved);
    $moved = Models\Posts::makeForUserId(
        $db,
        shape('id' => 15, 'title' => 'Moved'),
        99,
    );
    $kept = await $relation->save($moved);
    $count = await Models\Posts::query($db)->where(#user_id, 1)->count();
    invariant(
        $created->exists &&
            C\count($many) === 2 &&
            $saved === $unsaved &&
            $kept === $moved &&
            $moved->user_id === 1 &&
            $count === 7,
        'Created and saved models belong to the parent',
    );
    $first = await $relation->one()->getResults();
    invariant(
        $first is nonnull && $first->user_id === 1,
        'One narrows a has-many relation to a has-one',
    );
    $none = new Models\Users($db);
    $nothing = await $none->posts()->getResults();
    invariant($nothing === vec[], 'An unsaved parent has no related models');
}

function belongs_to_relation_writes(
    Hacklar\Executor $db,
    Models\Users $owner,
): void {
    $post = new Models\Posts($db);
    $relation = $post->author();
    invariant(
        $relation->getQualifiedForeignKeyName() === 'posts.user_id' &&
            $relation->getQualifiedOwnerKeyName() === 'users.id',
        'Belongs-to key names are qualified by table',
    );
    $returned = $relation->associate($owner);
    invariant(
        $returned === $post &&
            $post->user_id === 1 &&
            $post->getRelation(#author) === $owner,
        'Associate sets the foreign key and caches the owner',
    );
    $failed = false;
    try {
        $relation->dissociate();
    } catch (\HH\InvariantException $_) {
        $failed = true;
    }
    $alias = false;
    try {
        $relation->disassociate();
    } catch (\HH\InvariantException $_) {
        $alias = true;
    }
    invariant(
        $failed && $alias,
        'A required foreign key cannot be dissociated',
    );
}

async function one_of_many_relationships(
    Hacklar\Executor $connection,
): Awaitable<void> {
    await Models\Users::insertMany(
        vec[
            shape(
                'id' => 80,
                'name' => 'Rated',
                'email' => 'rated@example.test',
            ),
            shape(
                'id' => 81,
                'name' => 'Unrated',
                'email' => 'unrated@example.test',
            ),
        ],
        $connection,
    );
    await Models\Posts::insertMany(
        vec[
            shape(
                'id' => 80,
                'user_id' => 80,
                'title' => 'First low',
                'rating' => 1.0,
                'metadata' => null,
            ),
            shape(
                'id' => 81,
                'user_id' => 80,
                'title' => 'Second low',
                'rating' => 1.0,
                'metadata' => null,
            ),
            shape(
                'id' => 82,
                'user_id' => 80,
                'title' => 'Middle',
                'rating' => 4.0,
                'metadata' => 'tier-middle',
            ),
            shape(
                'id' => 83,
                'user_id' => 80,
                'title' => 'First high',
                'rating' => 5.0,
                'metadata' => null,
            ),
            shape(
                'id' => 84,
                'user_id' => 80,
                'title' => 'Second high',
                'rating' => 5.0,
                'metadata' => 'rated',
            ),
            shape(
                'id' => 85,
                'user_id' => 80,
                'title' => 'Unrated with rated',
                'rating' => null,
                'metadata' => null,
            ),
            shape(
                'id' => 86,
                'user_id' => 81,
                'title' => 'Unrated alone',
                'rating' => null,
                'metadata' => null,
            ),
        ],
        $connection,
    );
    $db = new EagerQueryCounter($connection);
    $parent = await Models\Users::query($db)->findOrFail(80);
    $unrated = await Models\Users::query($db)->findOrFail(81);
    $all = await $parent->topPost()->getQuery()->orderBy(#id)->get();
    $sole = await $parent->topPost()->sole();
    $filtered = await $parent->topPost()->getQuery()->where(#id, 83)->first();
    $lowest = await $parent->topPost()
        ->ofMany(#rating, Hacklar\Direction::ASC)
        ->getResults();
    $missing = await $unrated->topPost()->getResults();
    invariant(
        Vec\map($all, $post ==> $post->id) === vec[84] &&
            $sole->id === 84 &&
            $filtered is null &&
            $lowest?->id === 80 &&
            $missing is null,
        'One-of-many resolves ties by primary key, ignores null ranks and filters the winner',
    );

    $oldestRated =
        await $parent->topPost()->oldestOfMany(#rating)->getResults();
    $latestRated =
        await $parent->topPost()->latestOfMany(#rating)->getResults();
    $oldestById = await $parent->topPost()->oldestOfMany(#id)->getResults();
    $oldest = await $parent->topPost()->oldestOfMany()->getResults();
    $latest = await $parent->topPost()->latestOfMany()->getResults();
    invariant(
        $oldestRated?->id === 81 &&
            $latestRated?->id === 84 &&
            $oldestById?->id === 80 &&
            $oldest?->id === 80 &&
            $latest?->id === 85,
        'One-of-many helpers default to the primary key and break ties on a separate key by its maximum',
    );

    $highestRating = tuple(Models\PostsFields::rating, Hacklar\Direction::DESC);
    $lowestRating = tuple(Models\PostsFields::rating, Hacklar\Direction::ASC);
    $lowestMetadata =
        tuple(Models\PostsFields::metadata, Hacklar\Direction::ASC);
    $highestMetadata =
        tuple(Models\PostsFields::metadata, Hacklar\Direction::DESC);
    $lowestId = tuple(Models\PostsFields::id, Hacklar\Direction::ASC);
    $byRating = await $parent->topPost()
        ->ofManyColumns(vec[$highestRating, $lowestMetadata])
        ->getResults();
    $byImplicitKey = await $parent->topPost()
        ->ofManyColumns(vec[$lowestRating])
        ->getResults();
    $byExplicitKey = await $parent->topPost()
        ->ofManyColumns(vec[$highestRating, $lowestId])
        ->getResults();
    $byMetadata = await $parent->topPost()
        ->ofManyColumns(vec[$highestMetadata, $highestRating])
        ->getResults();
    $noSecondaryMatch = await $parent->topPost()
        ->ofManyColumns(vec[$lowestRating, $lowestMetadata])
        ->getResults();
    $byDefaultKey =
        await $parent->topPost()->ofManyColumns(vec[])->getResults();
    invariant(
        $byRating?->id === 84 &&
            $byImplicitKey?->id === 81 &&
            $byExplicitKey?->id === 83 &&
            $byMetadata?->id === 82 &&
            $noSecondaryMatch is null &&
            $byDefaultKey?->id === 85,
        'Ordered aggregates retain their precedence and skip missing ranks within the winning prefix',
    );

    $registered = Models\Posts::getAllGlobalScopes();
    $calls = new \HH\Lib\Ref(0);
    Models\Posts::addGlobalScope('exclude-highest', (
        \Illuminate\Database\Eloquent\Builder<
            Models\PostsFields,
            Models\Posts,
            Models\PostsRelations,
        > $query,
    ) ==> {
        $calls->value++;
        $query->where(#id, 84, Hacklar\Comparison::NE);
    });
    try {
        $scoped = await $parent->topPost()->getResults();
        $beforeBatch = $db->queries;
        $models = await Models\Users::query($db)->whereIn(#id, vec[80, 81])
            ->orderBy(#id)
            ->with(#topPost)
            ->get();
        invariant(
            $db->queries === $beforeBatch + 2 &&
                $scoped?->id === 83 &&
                $models[0]->getRelation(#topPost)?->id === 83 &&
                $models[1]->relationLoaded(#topPost) &&
                $models[1]->getRelation(#topPost) is null,
            'Global scopes constrain candidates once per query and eager loading batches parents',
        );
        $unscoped = await $parent->topPost()
            ->getQuery()
            ->withoutGlobalScope('exclude-highest')
            ->first();
        invariant(
            $unscoped?->id === 84 && $calls->value === 2,
            'Removing a global scope restores the unscoped winner',
        );
        await one_of_many_candidate_callbacks($parent, $highestRating);
    } finally {
        Models\Posts::setAllGlobalScopes($registered);
    }
}

async function one_of_many_candidate_callbacks(
    Models\Users $owner,
    \Illuminate\Database\Eloquent\OneOfManyAggregate<Models\PostsFields>
        $rating,
): Awaitable<void> {
    $configured = new \HH\Lib\Ref(0);
    $scope = (Models\PostsQuery $query) ==> {
        $configured->value++;
        $query->whereBetween(#rating, tuple(4.0, 5.0))
            ->anyOf(
                $group ==>
                    $group->where(#id, 82)->whereLike(#title, 'Second high'),
            );
    };
    $ranked = $owner->topPost()->ofManyColumns(vec[$rating], $scope);
    $filtered = await $ranked->getResults();
    $repeated = await $ranked->getResults();
    invariant(
        $filtered?->id === 82 &&
            $repeated?->id === 82 &&
            $configured->value === 1,
        'A grouped candidate filter composes once and selects the next scoped winner',
    );
    $unscoped = await $ranked->getQuery()
        ->withoutGlobalScope('exclude-highest')
        ->first();
    invariant(
        $unscoped?->id === 84 && $configured->value === 1,
        'Removing a global scope preserves candidate filters',
    );

    $outer = $owner->topPost();
    $query = $outer->getQuery()->where(#id, 82);
    $rank = $outer->ofManyColumns(
        vec[$rating],
        (Models\PostsQuery $candidate) ==>
            $candidate->whereIn(#id, vec[82, 83]),
    );
    $missing = await $rank->getResults();
    invariant(
        $missing is null && $query->getModel()->getTable() === 'posts',
        'An outer predicate set before ranking still applies to the selected row',
    );

    try {
        $ranked->ofManyColumns(
            vec[$rating],
            (Models\PostsQuery $candidate) ==> $candidate->limit(0),
        );
        invariant_violation('A candidate filter must not set a limit');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() ===
                'A one-of-many candidate callback can only add predicates',
            'Unsupported rank options fail at configuration time',
        );
    }
    $preserved = await $ranked->getResults();
    invariant(
        $preserved?->id === 84,
        'A rejected candidate callback does not replace the existing rank',
    );
}

final class EagerQueryCounter implements Hacklar\Executor {
    public int $queries = 0;

    public function __construct(private Hacklar\Executor $connection) {}

    public function dialect(): Hacklar\Dialect {
        return $this->connection->dialect();
    }

    public function execute(
        Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->queries++;
        return $this->connection->execute($sql);
    }
}

async function polymorphic_relationship_loads(
    Hacklar\Executor $connection,
): Awaitable<void> {
    await $connection->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE notes (id BIGINT PRIMARY KEY, body TEXT NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
    ));
    await $connection->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id))',
    ));
    await Models\Users::insert(
        shape(
            'id' => 101,
            'name' => 'Member',
            'email' => 'morph-member@example.test',
        ),
        $connection,
    );
    await Models\Posts::insert(
        shape(
            'id' => 101,
            'user_id' => 101,
            'title' => 'Post',
        ),
        $connection,
    );
    await Models\Notes::insertMany(
        vec[
            shape(
                'id' => 1,
                'body' => 'post',
                'subject_type' => 'post',
                'subject_id' => 101,
            ),
            shape(
                'id' => 2,
                'body' => 'member',
                'subject_type' => 'member',
                'subject_id' => 101,
            ),
            shape(
                'id' => 3,
                'body' => 'same post',
                'subject_type' => 'post',
                'subject_id' => 101,
            ),
            shape(
                'id' => 4,
                'body' => 'orphan',
                'subject_type' => 'post',
                'subject_id' => 199,
            ),
            shape(
                'id' => 5,
                'body' => 'empty',
                'subject_type' => null,
                'subject_id' => null,
            ),
        ],
        $connection,
    );
    await Models\NoteLinks::insertMany(
        vec[
            shape('note_id' => 1, 'linked_type' => 'post', 'linked_id' => 101),
            shape(
                'note_id' => 2,
                'linked_type' => 'member',
                'linked_id' => 101,
            ),
        ],
        $connection,
    );

    $db = new EagerQueryCounter($connection);
    $subject = Models\Notes::relation(#subject);
    $author = Models\Posts::relation(#author);
    $profile = Models\Users::relation(#profileNote);
    $notes = Models\Posts::relation(#notes);
    $postTarget = (?Models\NotesSubject $value) ==>
        $value is Models\NotesSubjectPost ? $value->model : null;
    $memberTarget = (?Models\NotesSubject $value) ==>
        $value is Models\NotesSubjectMember ? $value->model : null;
    $loaded = await Models\Notes::query($db)->orderBy(#id)
        ->withEager(
            $subject,
            $subject->morphWith($postTarget, $author),
            $subject->morphWith($memberTarget, $profile),
        )
        ->get();
    $post = $postTarget($loaded[0]->getRelation(#subject)) as nonnull;
    $member = $memberTarget($loaded[1]->getRelation(#subject)) as nonnull;
    $samePost = $postTarget($loaded[2]->getRelation(#subject)) as nonnull;
    invariant(
        $db->queries === 5 &&
            $post->title === 'Post' &&
            $post->getRelation(#author)?->name === 'Member' &&
            \spl_object_hash($post) === \spl_object_hash($samePost) &&
            \spl_object_hash($post->getConnection()) ===
                \spl_object_hash($db) &&
            $member->name === 'Member' &&
            $member->getRelation(#profileNote)?->id === 2 &&
            $loaded[3]->relationLoaded(#subject) &&
            $loaded[3]->getRelation(#subject) is null &&
            $loaded[4]->relationLoaded(#subject) &&
            $loaded[4]->getRelation(#subject) is null,
        'Polymorphic loading batches by discriminator, shares targets and applies typed nesting independently',
    );

    await $loaded[0]->loadMissingEager(
        $subject->morphWith($postTarget, $notes),
    );
    invariant(
        $db->queries === 6 &&
            Vec\sort(
                Vec\map($post->getRelation(#notes), $note ==> $note->id),
            ) ===
                vec[1, 3],
        'Missing nested loads traverse the cached morph and retain reverse alias filtering',
    );
    $post->setRelation(#notes, vec[$loaded[0]]);
    $array = $loaded[0]->toArray();
    $subjectArray = ($array['subject'] ?? null) as dict<_, _>;
    $reverseArray = ($subjectArray['notes'] ?? null) as vec<_>;
    $emptyArray = $loaded[4]->relationsToArray();
    invariant(
        ($subjectArray['id'] ?? null) === 101 &&
            $reverseArray === vec[$loaded[0]->attributesToArray()] &&
            C\contains_key($emptyArray, 'subject') &&
            $emptyArray['subject'] is null,
        'Array export includes the underlying morph and handles cached cycles',
    );

    $record = await Models\Notes::query($db)->findOrFail(1);
    $linkedPosts = Models\Notes::relation(#linkedPosts);
    $pivots = await Models\Notes::query($db)->orderBy(#id)
        ->withEager(
            $linkedPosts->with($author),
            Models\Notes::relation(#linkedMembers),
        )
        ->get();
    $pivotPost = $pivots[0]->getRelation(#linkedPosts)[0];
    invariant(
        $db->queries === 13 &&
            $pivotPost->id === 101 &&
            $pivotPost->getRelation(#author)?->name === 'Member' &&
            $pivots[0]->getRelation(#linkedMembers) === vec[] &&
            $pivots[1]->getRelation(#linkedPosts) === vec[] &&
            $pivots[1]->getRelation(#linkedMembers)[0]->id === 101,
        'Polymorphic pivot batches isolate shared target keys and support nested loading',
    );

    $lazy = await $record->getRelationValue(#subject);
    $same = await $record->getRelationValue(#subject);
    $empty = await (new Models\Posts($db))->getRelationValue(#notes);
    invariant(
        $db->queries === 14 &&
            $lazy is Models\NotesSubjectPost &&
            $same is Models\NotesSubjectPost &&
            \spl_object_hash($lazy) === \spl_object_hash($same) &&
            $empty === vec[],
        'Lazy labels cache the typed wrapper and skip queries for an unset parent key',
    );
    $unsaved = new Models\Notes($db);
    $unsaved->subject_type = 'member';
    $unsaved->subject_id = 101;
    await $unsaved->loadEager($subject);
    invariant(
        $memberTarget($unsaved->getRelation(#subject))?->id === 101 &&
            $db->queries === 15,
        'Morph matching uses the references of an unsaved declaring model',
    );
    await direct_morph_to_relation($db, $record, $post, $member);
    await reverse_morph_relations($db, $post, $member);
    await polymorphic_one_of_many($db);
}

async function polymorphic_one_of_many(EagerQueryCounter $db): Awaitable<void> {
    $post = await Models\Posts::create(
        shape('id' => 170, 'user_id' => 101, 'title' => 'Ranked morph'),
        $db,
    );
    $member = await Models\Users::create(
        shape(
            'id' => 170,
            'name' => 'Ranked morph',
            'email' => 'ranked-morph@example.test',
        ),
        $db,
    );
    await Models\Notes::insertMany(
        vec[
            shape(
                'id' => 319,
                'body' => 'aaa-foreign',
                'subject_type' => 'member',
                'subject_id' => 170,
            ),
            shape(
                'id' => 320,
                'body' => 'alpha',
                'subject_type' => 'post',
                'subject_id' => 170,
            ),
            shape(
                'id' => 321,
                'body' => 'alpha',
                'subject_type' => 'post',
                'subject_id' => 170,
            ),
            shape(
                'id' => 322,
                'body' => 'middle',
                'subject_type' => 'post',
                'subject_id' => 170,
            ),
            shape(
                'id' => 323,
                'body' => 'omega',
                'subject_type' => 'post',
                'subject_id' => 170,
            ),
            shape(
                'id' => 324,
                'body' => 'omega',
                'subject_type' => 'post',
                'subject_id' => 170,
            ),
            shape(
                'id' => 325,
                'body' => 'zz-hidden',
                'subject_type' => 'post',
                'subject_id' => 170,
            ),
            shape(
                'id' => 326,
                'body' => 'zzz-foreign',
                'subject_type' => 'member',
                'subject_id' => 170,
            ),
            shape(
                'id' => 327,
                'body' => 'zzzz-other-key',
                'subject_type' => 'post',
                'subject_id' => 171,
            ),
        ],
        $db,
    );
    $registered = Models\Notes::getAllGlobalScopes();
    $calls = new \HH\Lib\Ref(0);
    Models\Notes::addGlobalScope('rank-visible', $query ==> {
        $calls->value++;
        $query->where(#body, 'zz-hidden', Hacklar\Comparison::NE);
    });
    try {
        $before = $db->queries;
        $latest = await $post->notesRelation()
            ->one()
            ->latestOfMany()
            ->getResults();
        invariant(
            $latest is nonnull &&
                $latest->id === 324 &&
                $calls->value === 1 &&
                $db->queries === $before + 1,
            'One ranked read applies the discriminator, owner key and global scope to the candidates',
        );
        $oldest = await $post->notesRelation()
            ->one()
            ->oldestOfMany()
            ->getResults();
        $latestBody = await $post->notesRelation()
            ->one()
            ->latestOfMany(#body)
            ->getResults();
        $oldestBody = await $post->notesRelation()
            ->one()
            ->oldestOfMany(#body)
            ->getResults();
        $minimum = await $post->notesRelation()
            ->one()
            ->ofMany(#body, Hacklar\Direction::ASC)
            ->getResults();
        $ordered = await $post->notesRelation()
            ->one()
            ->ofManyColumns(vec[
                tuple(Models\NotesFields::body, Hacklar\Direction::DESC),
                tuple(Models\NotesFields::id, Hacklar\Direction::ASC),
            ])
            ->getResults();
        $memberLatest = await $member->profileNoteRelation()
            ->latestOfMany()
            ->getResults();
        $memberOldest = await $member->profileNoteRelation()
            ->oldestOfMany()
            ->getResults();
        invariant(
            $oldest?->id === 320 &&
                $latestBody?->id === 324 &&
                $oldestBody?->id === 321 &&
                $minimum?->id === 320 &&
                $ordered?->id === 323 &&
                $memberLatest?->id === 326 &&
                $memberOldest?->id === 319,
            'Each morph type has its own winner and preserves the helper-specific primary key tie breaks',
        );
        $withHidden = await $post->notesRelation()
            ->one()
            ->latestOfMany()
            ->getQuery()
            ->withoutGlobalScope('rank-visible')
            ->first();
        $filtered = await $post->notesRelation()
            ->one()
            ->latestOfMany()
            ->getQuery()
            ->where(#body, 'middle')
            ->first();
        $otherKey = await (new Models\Posts($db))->notesRelation()
            ->one()
            ->latestOfMany()
            ->getResults();
        invariant(
            $withHidden?->id === 325 && $filtered is null && $otherKey is null,
            'Removal changes the candidate scope while ordinary filters still apply to the winner',
        );
        $candidateScope = (Models\NotesQuery $query) ==> $query->anyOf(
            $choices ==>
                $choices->where(#body, 'alpha')->whereLike(#body, 'zz%'),
        );
        $ranked = $post->notesRelation()->one()->ofManyColumns(
            vec[
                tuple(Models\NotesFields::body, Hacklar\Direction::DESC),
            ],
            $candidateScope,
        );
        $withFilter = await $ranked->getResults();
        $againstOtherTypes = await $ranked->getQuery()
            ->withoutGlobalScope('rank-visible')
            ->first();
        invariant(
            $withFilter?->id === 321 && $againstOtherTypes?->id === 325,
            'Grouped predicates preserve morph ownership, scope removal, and rank tie breaks',
        );

        invariant(
            \spl_object_hash($latest->getConnection()) ===
                \spl_object_hash($db),
            'A ranked result keeps the parent executor',
        );
        $latest->body = 'edited winner';
        invariant(
            await $latest->save(),
            'A ranked result uses normal whole-model save',
        );
        $stored = await Models\Notes::findOrFail(324, $db);
        $competing = await Models\Notes::findOrFail(326, $db);
        invariant(
            $stored->body === 'edited winner' &&
                $stored->subject_type === 'post' &&
                $competing->body === 'zzz-foreign' &&
                $competing->subject_type === 'member',
            'Saving the winner persists the selected model without touching the competing morph type',
        );
    } finally {
        Models\Notes::setAllGlobalScopes($registered);
    }
}

async function reverse_morph_relations(
    EagerQueryCounter $db,
    Models\Posts $post,
    Models\Users $member,
): Awaitable<void> {
    $relation = $post->notesRelation();
    invariant(
        $relation->getMorphClass() === 'post' &&
            $relation->getMorphType() === 'subject_type' &&
            $relation->getQualifiedMorphType() === 'notes.subject_type' &&
            $relation->getParentKey() === 101 &&
            $relation->getLocalKeyName() === 'id' &&
            $relation->getForeignKeyName() === 'subject_id' &&
            \spl_object_hash($relation->getParent()) ===
                \spl_object_hash($post),
        'Reverse polymorphic objects expose their morph and key metadata',
    );
    $scopes = Models\Notes::getAllGlobalScopes();
    Models\Notes::addGlobalScope('reverse-test', $query ==> {
        $query->where(#body, 'same post', Hacklar\Comparison::NE);
    });
    try {
        $filtered = await $post->notesRelation()->getResults();
        $specific = $post->notesRelation();
        $query = $specific->getQuery()
            ->withoutGlobalScope('reverse-test')
            ->where(#body, 'same post');
        $bindings = $query->toSql()->bindings();
        $one = $specific->one();
        $converted = $one->getQuery();
        invariant(
            $bindings === $converted->toSql()->bindings() &&
                \spl_object_hash($query) === \spl_object_hash($converted),
            'one shares the scoped query without duplicate predicates',
        );
        $found = await $one->getResults();
        invariant(
            Vec\map($filtered, $row ==> $row->id) === vec[6],
            'MorphMany applies the related global scope',
        );
        invariant(
            $found?->id === 3,
            'Removing a related global scope permits the requested match',
        );
    } finally {
        Models\Notes::setAllGlobalScopes($scopes);
    }
    $blank = (new Models\Users($db))->profileNoteRelation();
    $noRelated = (new Models\Posts($db))->notesRelation();
    $before = $db->queries;
    $empty = await $blank->getResults();
    $noRows = await $noRelated->getResults();
    invariant(
        $empty is null && $noRows === vec[] && $db->queries === $before,
        'Unbound reverse relations skip reads',
    );
    try {
        $blank->make(shape('id' => 201, 'body' => 'Invalid'));
        invariant_violation('An unbound relation must reject related writes');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'A relation write needs a parent key',
            'A write requires an owner key',
        );
    }

    $profile = $member->profileNoteRelation();
    $made = $profile->make(shape('id' => 201, 'body' => 'Made for member'));
    $inverse = $made->getRelation(#subject);
    invariant(
        !$made->exists &&
            $db->queries === $before &&
            $made->subject_type === 'member' &&
            $made->subject_id === 101 &&
            $inverse is Models\NotesSubjectMember &&
            \spl_object_hash($inverse->model) === \spl_object_hash($member),
        'Make stamps both morph fields and attaches the live inverse without inserting',
    );
    $attached = await $profile->save($made);
    invariant(
        $attached is nonnull && $attached->exists,
        'Saving a related child performs a model insert',
    );
    $moved = await $relation->save($made);
    $stored = await Models\Notes::findOrFail(201, $db);
    invariant(
        $moved is nonnull &&
            \spl_object_hash($moved) === \spl_object_hash($made) &&
            $stored->subject_type === 'post' &&
            $stored->subject_id === 101 &&
            $made->getRelation(#subject) is Models\NotesSubjectPost,
        'Saving an existing child rewrites the discriminator at an overlapping key',
    );

    $created = new \HH\Lib\Ref<vec<int>>(vec[]);
    Models\Notes::creating($note ==> {
        if ($note->body === 'Veto') return Hacklar\EventDecision::veto();
        return null;
    });
    Models\Notes::created($note ==> {
        $created->value[] = $note->id;
        return null;
    });
    try {
        $new = await $profile->create(
            shape('id' => 202, 'body' => 'Profile via model'),
        );
        $blocked =
            await $relation->create(shape('id' => 203, 'body' => 'Veto'));
        $unwritten =
            new Models\Notes($db, shape('id' => 204, 'body' => 'Veto'));
        $vetoed = await $relation->save($unwritten);
        invariant(
            $new->exists &&
                $new->subject_type === 'member' &&
                !$blocked->exists &&
                $vetoed is null &&
                !$unwritten->exists &&
                $created->value === vec[202],
            'Create and save use normal mutable-model lifecycle and veto behavior',
        );
        $forced =
            await $relation->forceCreate(shape('id' => 206, 'body' => 'Veto'));
        $forcedMany = await $relation->forceCreateMany(vec[
            shape('id' => 206, 'body' => 'Veto'),
        ]);
        $quiet = await $relation->createQuietly(
            shape('id' => 206, 'body' => 'Veto'),
        );
        $quietMany = await $relation->createManyQuietly(vec[
            shape('id' => 207, 'body' => 'Veto'),
        ]);
        $forcedQuiet = await $relation->forceCreateQuietly(
            shape('id' => 208, 'body' => 'Veto'),
        );
        $forcedQuietMany = await $relation->forceCreateManyQuietly(vec[
            shape('id' => 209, 'body' => 'Veto'),
        ]);
        $savedQuiet = await $relation->saveQuietly(
            new Models\Notes($db, shape('id' => 210, 'body' => 'Veto')),
        );
        $savedQuietMany = await $relation->saveManyQuietly(vec[
            new Models\Notes($db, shape('id' => 211, 'body' => 'Veto')),
        ]);
        $quietModels = Vec\concat(
            vec[$quiet, $forcedQuiet],
            $quietMany,
            $forcedQuietMany,
            $savedQuietMany,
        );
        invariant(
            !$forced->exists &&
                !$forcedMany[0]->exists &&
                $savedQuiet is nonnull &&
                $savedQuiet->exists &&
                C\every($quietModels, $model ==> $model->exists) &&
                $created->value === vec[202],
            'Quiet relation writes skip model events; force writes keep them',
        );
        $quietModels[] = $savedQuiet;
        foreach ($quietModels as $model) {
            await $model->deleteQuietly();
        }
    } finally {
        Models\Notes::flushEventListeners();
    }
    $oldProfile = await $member->profileNote();
    $filteredProfile = $member->profileNoteRelation();
    $scoped = $filteredProfile->getQuery()->where(#body, 'Profile via model');
    $selected = await $filteredProfile->getResults();
    invariant(
        $scoped->getModel()->getTable() === 'notes' &&
            $oldProfile?->id === 2 &&
            $selected?->id === 202,
        'Legacy MorphOne ordering and typed object filtering use the same target query',
    );

    $otherConnection = new EagerQueryCounter($db);
    $foreignModel = new Models\Notes(
        $otherConnection,
        shape('id' => 205, 'body' => 'Foreign model'),
    );
    $before = $db->queries;
    try {
        await $relation->save($foreignModel);
        invariant_violation(
            'A related write must not silently use another executor',
        );
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() ===
                'A related model must use the same connection' &&
                !$foreignModel->exists &&
                $db->queries === $before,
            'Executor compatibility is checked before mutation or persistence',
        );
    }
}

async function direct_morph_to_relation(
    EagerQueryCounter $db,
    Models\Notes $note,
    Models\Posts $post,
    Models\Users $member,
): Awaitable<void> {
    $relation = $note->subjectRelation();
    $child = $relation->getChild();
    invariant(
        \spl_object_hash($child) === \spl_object_hash($note) &&
            \spl_object_hash($relation->getParent()) ===
                \spl_object_hash($note) &&
            $relation->getRelationName() === 'subject' &&
            $relation->getMorphType() === 'subject_type' &&
            $relation->getForeignKeyName() === 'subject_id' &&
            $relation->getOwnerKeyName() === 'id' &&
            $relation->getParentKey() === 101,
        'MorphTo exposes the declaring child and current keys',
    );
    $legacy = await Models\Notes::findSubject($db, 'post', 101);
    invariant(
        $legacy is Models\NotesSubjectPost,
        'Static lookup keeps its typed result',
    );
    $scopes = Models\Posts::getAllGlobalScopes();
    Models\Posts::addGlobalScope('hidden-morph-test', $query ==> {
        $query->where(#title, 'Hidden');
    });
    try {
        invariant(
            (await $relation->getResults()) is null,
            'Targets apply their normal global scopes',
        );
        $scoped = (clone $relation)->constrain(shape(
            'post' => (Models\PostsQuery $query) ==>
                $query->where(#title, 'Missing'),
            'member' => $_query ==> invariant_violation(
                'The member callback applies only to member targets',
            ),
        ));
        $scoped = $scoped->constrain(shape(
            'post' => (Models\PostsQuery $query) ==> $query
                ->withoutGlobalScope('hidden-morph-test')
                ->where(#title, 'Post')
                ->with(#author),
        ));
        $loaded = await $scoped->getResults();
        $ordinary = await $note->subject();
        invariant(
            $loaded is Models\NotesSubjectPost &&
                $loaded->model
                    ->getRelation(#author)
                    ?->id ===
                    101 &&
                \spl_object_hash($loaded->model->getConnection()) ===
                    \spl_object_hash($db) &&
                $ordinary is null,
            'Per-type callbacks receive the generated builder and honor removal of target scopes',
        );
    } finally {
        Models\Posts::setAllGlobalScopes($scopes);
    }

    $before = $db->queries;
    $target = new Models\NotesSubjectMember($member);
    $associated = $relation->associate($target);
    invariant(
        $db->queries === $before &&
            \spl_object_hash($associated) === \spl_object_hash($note) &&
            $note->isDirty(vec['subject_type']) &&
            !$note->isDirty('subject_id') &&
            $note->subject_type === 'member' &&
            $note->subject_id === 101 &&
            \spl_object_hash($note->getRelation(#subject) as nonnull) ===
                \spl_object_hash($target),
        'Association replaces the type and caches the exact target even when IDs overlap',
    );
    $stored = await Models\Notes::findOrFail($note->id, $db);
    invariant($stored->subject_type === 'post', 'Association waits for save');
    invariant(await $note->save(), 'Saving persists the association');
    await $stored->refresh();
    await $stored->load(#subject);
    invariant(
        $stored->subject_type === 'member' &&
            $stored->subject_id === 101 &&
            $stored->getRelation(#subject) is Models\NotesSubjectMember,
        'The batched loader reads the persisted discriminator and key',
    );
    $before = $db->queries;
    $clear = $relation->dissociate();
    $empty = await $relation->getResults();
    invariant(
        \spl_object_hash($clear) === \spl_object_hash($note) &&
            $note->subject_type is null &&
            $note->subject_id is null &&
            $relation->getParentKey() is null &&
            $relation->getOwnerKeyName() is null &&
            $note->relationLoaded(#subject) &&
            $note->getRelation(#subject) is null &&
            $empty is null &&
            $db->queries === $before,
        'Dissociation clears both writable attributes and caches a related null without looking up a target',
    );
    invariant(await $note->save(), 'Saving persists dissociation');
    await $stored->refresh();
    invariant(
        $stored->subject_type is null && $stored->subject_id is null,
        'Both stored keys were cleared',
    );

    $new = new Models\Notes($db, shape('id' => 6, 'body' => 'New'));
    $birth = $new->subjectRelation();
    $before = $db->queries;
    invariant(
        (await $birth->getResults()) is null,
        'An unsaved blank child has no target',
    );
    await $new->load(#subject);
    invariant(
        $db->queries === $before && $new->getRelation(#subject) is null,
        'Eager loading also skips blank children',
    );
    $new = $birth->associate(new Models\NotesSubjectPost($post));
    invariant(
        await $new->save(),
        'An inserted child persists its associated pair',
    );
    $loaded = await Models\Notes::findOrFail(6, $db);
    invariant(
        (await $loaded->subject()) is Models\NotesSubjectPost,
        'Legacy async relation still resolves after insert',
    );

    $invalidTarget = new Models\NotesSubjectPost(new Models\Posts($db));
    try {
        $birth->associate($invalidTarget);
        invariant_violation(
            'An unset owner key must fail before changing the morph columns',
        );
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'Missing database field id' &&
                $new->subject_type === 'post' &&
                $new->subject_id === 101,
            'Invalid association leaves both keys intact',
        );
    }
    $new = $birth->disassociate();
    $new->subject_id = 101;
    try {
        await $birth->getResults();
        invariant_violation(
            'Partial references must fail before querying a target',
        );
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'Incomplete polymorphic key',
            'A partial reference is rejected',
        );
    }
    $new->subject_type = 'unknown';
    $before = $db->queries;
    try {
        await $birth->getResults();
        invariant_violation(
            'An unlisted discriminator must not select a target',
        );
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'Unknown morph type unknown' &&
                $db->queries === $before,
            'A discriminator can only select a configured target',
        );
    }
}

async function builder_relationship_loads(
    Hacklar\Executor $db,
): Awaitable<void> {
    await Models\Users::insert(
        shape(
            'id' => 2,
            'name' => 'No posts',
            'email' => 'no-posts@example.test',
        ),
        $db,
    );
    $db = new EagerQueryCounter($db);
    $query = Models\Posts::query($db)->orderBy(#id)->with(#author, #author);
    $loaded = await $query->get();
    $firstAuthor = $loaded[0]->getRelation(#author);
    $lastAuthor = $loaded[2]->getRelation(#author);
    invariant(
        $db->queries === 2 &&
            C\count($loaded) === 3 &&
            $firstAuthor is nonnull &&
            $lastAuthor is nonnull &&
            $firstAuthor->name === 'Bea' &&
            \spl_object_hash($firstAuthor) === \spl_object_hash($lastAuthor) &&
            \spl_object_hash($lastAuthor->getConnection()) ===
                \spl_object_hash($db) &&
            $loaded[1]->relationLoaded(#author) &&
            $loaded[1]->getRelation(#author) is null,
        'Duplicate labels and shared foreign keys use one batch and attach typed results and null to the queried models',
    );

    $models = await $query->getModels();
    invariant(
        $db->queries === 3 && !$models[0]->relationLoaded(#author),
        'Get-models hydrates without eager loading',
    );
    $matched = await $query->eagerLoadRelations($models);
    invariant(
        $db->queries === 4 &&
            \spl_object_hash($models[0]) === \spl_object_hash($matched[0]) &&
            $models[0]->relationLoaded(#author),
        'Eager loading attaches results to the original hydrated objects',
    );
    $empty = await (clone $query)->where(#id, -1)->get();
    $emptyPage = await (clone $query)->where(#id, -1)->paginate(1);
    invariant(
        $db->queries === 6 &&
            C\is_empty($empty) &&
            C\is_empty($emptyPage->items()),
        'Empty get and count pagination skip relationship queries',
    );

    $users = Models\Users::query($db)->orderBy(#id)->with(#posts, #topPost);
    $onlyTop = await (clone $users)->without(#posts)->first();
    $onlyPosts = await (clone $users)->withOnly(#posts)->get();
    $all = await $users->get();
    invariant(
        $onlyTop is nonnull &&
            !$onlyTop->relationLoaded(#posts) &&
            $onlyTop->getRelation(#topPost)?->id === 3 &&
            !$onlyPosts[0]->relationLoaded(#topPost) &&
            C\count($onlyPosts[0]->getRelation(#posts)) === 2 &&
            $onlyPosts[1]->getRelation(#posts) === vec[] &&
            $all[0]->relationLoaded(#posts) &&
            $all[0]->relationLoaded(#topPost),
        'Clones keep independent relation selections and eagerly match to-many and ordered single results',
    );
    $calls = new \HH\Lib\Ref(0);
    $scoped = await (clone $users)->withOnly(#posts)
        ->withGlobalScope('eager-test', $builder ==> {
            $calls->value++;
            $builder->where(#id, 1)->with(#topPost);
        })
        ->paginate(1);
    invariant(
        $calls->value === 1 &&
            $scoped->total() === 1 &&
            $scoped->items()[0]->relationLoaded(#posts) &&
            $scoped->items()[0]->relationLoaded(#topPost),
        'Count pagination scopes apply once and keep eager selections made by the scope',
    );

    $simple = await (clone $query)->simplePaginate(1);
    $cursor = await (clone $query)->cursorPaginate(1);
    $grouped = await (clone $query)->firstPerGroup(#user_id);
    invariant(
        $simple->items()[0]->getRelation(#author)?->id === 1 &&
            $cursor->items()[0]->getRelation(#author)?->id === 1 &&
            Vec\map($grouped, $model ==> $model->relationLoaded(#author)) ===
                vec[true, true],
        'Simple and cursor pagination and grouped model reads eager load their attached results',
    );
}

async function nested_builder_relationship_loads(
    Hacklar\Executor $connection,
): Awaitable<void> {
    $db = new EagerQueryCounter($connection);
    $posts = Models\Users::relation(#posts);
    $top = Models\Users::relation(#topPost);
    $author = Models\Posts::relation(#author);
    $query = Models\Users::query($db)->orderBy(#id)
        ->withEager($posts->with($author))
        ->withEager($posts->with($author->with($top)), $posts)
        ->withEager($posts->with($author->with($posts)));
    $users = await $query->get();
    $loadedPosts = $users[0]->getRelation(#posts);
    $firstAuthor = $loadedPosts[0]->getRelation(#author);
    $sameAuthor = $loadedPosts[1]->getRelation(#author);
    invariant(
        $db->queries === 5 &&
            C\count($loadedPosts) === 2 &&
            $users[1]->getRelation(#posts) === vec[] &&
            $firstAuthor is nonnull &&
            $sameAuthor is nonnull &&
            \spl_object_hash($firstAuthor) === \spl_object_hash($sameAuthor) &&
            $sameAuthor->getRelation(#topPost)?->id === 3 &&
            C\count($sameAuthor->getRelation(#posts)) === 2,
        'Nested paths batch shared prefixes and retain the same related objects',
    );

    $nested = $users[0]->toArray();
    $nestedPosts = ($nested['posts'] ?? null) as vec<_>;
    $nestedAuthors = Vec\map(
        $nestedPosts,
        $post ==> (($post as dict<_, _>)['author'] ?? null) as dict<_, _>,
    );
    $nestedTopPost = ($nestedAuthors[0]['top_post'] ?? null) as dict<_, _>;
    invariant(
        $db->queries === 5 &&
            $nestedAuthors[0] === $nestedAuthors[1] &&
            ($nestedTopPost['id'] ?? null) === 3 &&
            $users[1]->relationsToArray() === dict['posts' => vec[]],
        'The loaded graph serializes shared nested instances and empty relations without queries',
    );

    $removed = await (clone $query)->without(#posts)->get();
    invariant(
        $db->queries === 6 && !$removed[0]->relationLoaded(#posts),
        'Removing a parent label clears its nested paths on the cloned query',
    );
    $page = await (clone $query)->withoutEagerLoads()
        ->withEager($posts->with($author))
        ->simplePaginate(1);
    $pagedAuthor = $page->items()[0]->getRelation(#posts)[0]
        ->getRelation(#author);
    invariant(
        $db->queries === 9 &&
            $pagedAuthor is nonnull &&
            $pagedAuthor->id === 1 &&
            !$pagedAuthor->relationLoaded(#topPost),
        'Pagination matches nested relations using the replacement selection',
    );

    $orphan = await Models\Posts::query($db)->where(#id, 2)
        ->withEager($author->with($posts))
        ->first();
    invariant(
        $db->queries === 11 &&
            $orphan is nonnull &&
            $orphan->relationLoaded(#author) &&
            $orphan->getRelation(#author) is null,
        'A null nested parent is cached and skips its child query',
    );
    await one_of_many_relationships($connection);
}

function model_relation_array_cycles(Hacklar\Executor $connection): void {
    $db = new EagerQueryCounter($connection);
    $owner = new Models\Users($db, shape(
        'id' => 40,
        'name' => 'Owner',
        'email' => 'owner@example.test',
        'bio' => null,
    ));
    $post = new Models\Posts($db, shape(
        'id' => 41,
        'user_id' => 40,
        'title' => 'Circular',
        'rating' => 1.5,
    ));
    $owner->setVisible(vec['id', 'name', 'bio', 'posts', 'topPost']);
    $owner->setRelation(#posts, vec[$post]);
    $owner->setRelation(#topPost, $post);
    $post->setRelation(#author, $owner);
    $post->setHidden(vec['user_id']);

    $attributes = dict['id' => 40, 'name' => 'Owner', 'bio' => null];
    $expectedPost = dict[
        'id' => 41,
        'title' => 'Circular',
        'rating' => 1.5,
        'author' => $attributes,
    ];
    $relations =
        dict['posts' => vec[$expectedPost], 'top_post' => $expectedPost];
    invariant(
        $owner->relationsToArray() === $relations &&
            $owner->toArray() === \HH\Lib\Dict\merge($attributes, $relations),
        'Circular ancestors contribute cast attributes and repeated sibling models serialize fully',
    );

    $owner->setHidden(vec['topPost']);
    invariant(
        $owner->relationsToArray() === dict['posts' => vec[$expectedPost]],
        'A hidden relation takes precedence over its visible name before snake casing',
    );
    $owner->makeVisible('topPost');
    $snake = Models\Users::$snakeAttributes;
    Models\Users::$snakeAttributes = false;
    try {
        invariant(
            $owner->relationsToArray() ===
                dict['posts' => vec[$expectedPost], 'topPost' => $expectedPost],
            'Models can retain the declared relation key casing',
        );
    } finally {
        Models\Users::$snakeAttributes = $snake;
    }

    $unloaded = new Models\Posts($db);
    invariant(
        !C\contains_key($unloaded->toArray(), 'author') &&
            !$unloaded->relationLoaded(#author),
        'Serializing a model does not lazy load an absent relation',
    );
    $unloaded->setRelation(#author, null);
    invariant(
        $unloaded->relationsToArray() === dict['author' => null] &&
            $db->queries === 0,
        'Loaded null relationships remain present without database access',
    );
}

async function nested_instance_relationship_loads(
    Hacklar\Executor $connection,
): Awaitable<void> {
    $db = new EagerQueryCounter($connection);
    $posts = Models\Users::relation(#posts);
    $top = Models\Users::relation(#topPost);
    $author = Models\Posts::relation(#author);

    $owner = await Models\Users::query($db)->findOrFail(1);
    await $owner->loadEager($posts);
    $originalPosts = $owner->getRelation(#posts);
    $cachedAuthor = new Models\Users($db, shape(
        'id' => 1,
        'name' => 'Cached author',
        'email' => 'cached-author@example.test',
    ));
    $originalPosts[0]->setRelation(#author, $cachedAuthor);
    $cachedAuthor->setRelation(#topPost, null);

    $withTop = $posts->with($author->with($top));
    $withPosts = $posts->with($author->with($posts));
    $loaded =
        await $owner->loadMissingEager($withTop, $withPosts, $posts, $withTop);
    $loadedPosts = $owner->getRelation(#posts);
    $otherAuthor = $loadedPosts[1]->getRelation(#author);
    $firstAuthor = $loadedPosts[0]->getRelation(#author);
    invariant(
        $db->queries === 5 &&
            $loaded === $owner &&
            $loadedPosts[0] === $originalPosts[0] &&
            $firstAuthor === $cachedAuthor &&
            $cachedAuthor->getRelation(#topPost) is null &&
            C\count($cachedAuthor->getRelation(#posts)) === 2 &&
            $otherAuthor is nonnull &&
            $otherAuthor->getRelation(#topPost)?->id === 3 &&
            C\count($otherAuthor->getRelation(#posts)) === 2,
        'Load-missing traverses cached models, preserves cached descendants, and batches overlapping prefixes',
    );

    await $owner->loadMissingEager($withTop, $withPosts);
    $empty = new Models\Users($db);
    $empty->setRelation(#posts, vec[]);
    await $empty->loadMissingEager($withTop, $withPosts);
    $orphan = new Models\Posts($db);
    $orphan->setRelation(#author, null);
    await $orphan->loadMissingEager($author->with($posts));
    invariant(
        $db->queries === 5 &&
            $empty->getRelation(#posts) === vec[] &&
            $orphan->getRelation(#author) is null,
        'Cached paths, empty collections and null parents skip queries',
    );

    $reloaded = await $owner->loadEager($withTop, $posts, $withTop);
    $newPosts = $reloaded->getRelation(#posts);
    $newAuthor = $newPosts[0]->getRelation(#author);
    $sameAuthor = $newPosts[1]->getRelation(#author);
    invariant(
        $db->queries === 8 &&
            $reloaded === $owner &&
            $newPosts[0] !== $originalPosts[0] &&
            $newAuthor is nonnull &&
            $newAuthor === $sameAuthor &&
            $newAuthor->getRelation(#topPost)?->id === 3,
        'Load replaces cached relations and shares batches across repeated prefixes',
    );

    await $owner->refresh();
    invariant(
        $db->queries === 10 &&
            $owner->relationLoaded(#posts) &&
            !$owner->getRelation(#posts)[0]->relationLoaded(#author),
        'Refresh reloads the model and its direct relations without replaying nested plans',
    );
}

final class PausingEagerExecutor implements Hacklar\Executor {
    public int $queries = 0;
    public bool $started = false;
    public bool $resume = false;

    public function __construct(private Hacklar\Executor $connection) {}

    public function dialect(): Hacklar\Dialect {
        return $this->connection->dialect();
    }

    public async function execute(
        Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->queries++;
        if ($this->queries === 1) {
            $this->started = true;
            while (!$this->resume)
                await \HH\Asio\usleep(1000);
        }
        return await $this->connection->execute($sql);
    }
}

async function nested_missing_load_preserves_concurrent_cache(
    Hacklar\Executor $connection,
): Awaitable<void> {
    $db = new PausingEagerExecutor($connection);
    $posts = Models\Users::relation(#posts);
    $author = Models\Posts::relation(#author);
    $top = Models\Users::relation(#topPost);
    $parent = new Models\Users($db);
    $post = new Models\Posts($db, shape(
        'id' => 1,
        'user_id' => 1,
        'title' => 'Cached post',
    ));
    $parent->setRelation(#posts, vec[$post]);

    $pending = $parent->loadMissingEager(
        $posts->with($author->with($top)),
        $posts->with($author),
    );
    while (!$db->started)
        await \HH\Asio\usleep(1000);
    $newer = new Models\Users($db, shape(
        'id' => 2,
        'name' => 'Newly cached author',
        'email' => 'newly-cached@example.test',
    ));
    $post->setRelation(#author, $newer);
    $db->resume = true;
    await $pending;

    $result = $post->getRelation(#author);
    invariant(
        $db->queries === 2 &&
            $result === $newer &&
            $newer->relationLoaded(#topPost) &&
            $newer->getRelation(#topPost) is null,
        'A nested load-missing resumes with the instance cached while its query was pending',
    );
}
