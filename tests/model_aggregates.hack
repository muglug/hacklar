namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use namespace HH\Lib\{C, Vec};

<<__EntryPoint>>
async function model_relation_aggregate_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    // MySQL cannot reference the same temporary table twice in a statement.
    $tables = dict[
        'users' => Hacklar\Sql::raw(
            'CREATE TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ),
        'posts' => Hacklar\Sql::raw(
            'CREATE TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ),
        'follows' => Hacklar\Sql::raw(
            'CREATE TABLE follows (follower_id BIGINT NOT NULL, followed_id BIGINT NOT NULL, PRIMARY KEY (follower_id, followed_id))',
        ),
        'notes' => Hacklar\Sql::raw(
            'CREATE TABLE notes (id BIGINT PRIMARY KEY, body TEXT NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
        ),
        'note_links' => Hacklar\Sql::raw(
            'CREATE TABLE note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id))',
        ),
    ];
    $created = vec[];
    try {
        foreach ($tables as $name => $ddl) {
            await $db->execute($ddl);
            $created[] = $name;
        }
        await seed_projection_rows($db);
        await relation_existence_wheres($db);
        await aggregate_projections($db);
        await polymorphic_eager_counts($db);
        await polymorphic_eager_constraints($db);
        await polymorphic_constraint_batches($db);
        echo "Eloquent relation aggregate projections passed\n";
    } finally {
        Models\Users::flushEventListeners();
        foreach (Vec\reverse($created) as $name)
            await $db->execute(
                Hacklar\Sql::raw('DROP TABLE ')->then(
                    Hacklar\Sql::identifier($name),
                ),
            );
        await $db->close();
    }
}

async function seed_projection_rows(Hacklar\Executor $db): Awaitable<void> {
    await Models\Users::insertMany(
        vec[
            shape(
                'id' => 1,
                'name' => 'Owner',
                'email' => 'owner@example.test',
                'score' => 1,
            ),
            shape(
                'id' => 2,
                'name' => 'Followed',
                'email' => 'followed@example.test',
                'score' => 2,
            ),
            shape(
                'id' => 3,
                'name' => 'Hidden',
                'email' => 'hidden@example.test',
                'score' => 20,
            ),
            shape(
                'id' => 4,
                'name' => 'Empty',
                'email' => 'empty@example.test',
                'score' => 3,
            ),
        ],
        $db,
    );
    await Models\Posts::insertMany(
        vec[
            shape(
                'id' => 10,
                'user_id' => 1,
                'title' => 'Alpha',
                'rating' => 2.0,
            ),
            shape(
                'id' => 11,
                'user_id' => 1,
                'title' => 'Hidden',
                'rating' => 8.0,
            ),
            shape(
                'id' => 12,
                'user_id' => 1,
                'title' => 'Victor',
                'rating' => 5.0,
            ),
            shape(
                'id' => 13,
                'user_id' => 1,
                'title' => 'Unrated',
                'rating' => null,
            ),
            shape(
                'id' => 20,
                'user_id' => 2,
                'title' => 'Followed',
                'rating' => 6.0,
            ),
            shape(
                'id' => 21,
                'user_id' => 3,
                'title' => 'Another followed',
                'rating' => 9.0,
            ),
            shape(
                'id' => 22,
                'user_id' => 21,
                'title' => 'Missing author',
                'rating' => null,
            ),
        ],
        $db,
    );
    await Models\Follows::insertMany(
        vec[
            shape('follower_id' => 1, 'followed_id' => 2),
            shape('follower_id' => 1, 'followed_id' => 3),
            shape('follower_id' => 2, 'followed_id' => 1),
        ],
        $db,
    );
    await Models\Notes::insertMany(
        vec[
            shape(
                'id' => 51,
                'body' => 'Profile',
                'subject_type' => 'member',
                'subject_id' => 1,
            ),
            shape(
                'id' => 52,
                'body' => 'Post',
                'subject_type' => 'post',
                'subject_id' => 1,
            ),
        ],
        $db,
    );
    await Models\NoteLinks::insertMany(
        vec[
            shape('note_id' => 51, 'linked_type' => 'member', 'linked_id' => 1),
            shape('note_id' => 52, 'linked_type' => 'member', 'linked_id' => 2),
            shape('note_id' => 52, 'linked_type' => 'post', 'linked_id' => 1),
        ],
        $db,
    );
}

// Users 1, 2 and 3 have posts (1 has four); user 4 has none.
async function relation_existence_wheres(
    Hacklar\Executor $db,
): Awaitable<void> {
    $q = () ==> Models\Users::query($db)->orderBy(#id);
    invariant(await $q()->has(#posts)->pluck(#id) === vec[1, 2, 3], 'has');
    invariant(
        await $q()->doesntHave(#posts)->pluck(#id) === vec[4],
        'doesntHave',
    );
    invariant(
        await $q()->has(#posts, Hacklar\Comparison::GTE, 2)->pluck(#id) ===
            vec[1],
        'has with a count',
    );
    invariant(
        await $q()->where(#id, 4)
            ->orHas(#posts, Hacklar\Comparison::GT, 3)
            ->pluck(#id) ===
            vec[1, 4],
        'orHas',
    );
    invariant(
        await $q()->where(#id, 1)->orDoesntHave(#posts)->pluck(#id) ===
            vec[1, 4],
        'orDoesntHave',
    );
    $rated = (
        \Illuminate\Database\Eloquent\Builder<
            Models\PostsFields,
            Models\Posts,
            Models\PostsRelations,
        > $query,
    ) ==> $query->where(#rating, 5.0, Hacklar\Comparison::GT);
    invariant(
        await $q()->whereHas(#posts, $rated)->pluck(#id) === vec[1, 2, 3],
        'whereHas',
    );
    invariant(
        await $q()->whereHas(#posts, $rated, Hacklar\Comparison::GTE, 2)
            ->pluck(#id) ===
            vec[],
        'whereHas with a count',
    );
    invariant(
        await $q()->where(#id, 4)->orWhereHas(#posts, $rated)->pluck(#id) ===
            vec[1, 2, 3, 4],
        'orWhereHas',
    );
    $top = (
        \Illuminate\Database\Eloquent\Builder<
            Models\PostsFields,
            Models\Posts,
            Models\PostsRelations,
        > $query,
    ) ==> $query->where(#rating, 7.0, Hacklar\Comparison::GT);
    invariant(
        await $q()->whereDoesntHave(#posts, $top)->pluck(#id) === vec[2, 4],
        'whereDoesntHave',
    );
    invariant(
        await $q()->where(#id, 1)
            ->orWhereDoesntHave(#posts, $top)
            ->pluck(#id) ===
            vec[1, 2, 4],
        'orWhereDoesntHave',
    );
    invariant(
        await $q()->whereRelation(#posts, #title, 'Followed')->pluck(#id) ===
            vec[2],
        'whereRelation',
    );
    invariant(
        await $q()->whereRelation(#posts, #rating, 6.0, Hacklar\Comparison::GTE)
            ->pluck(#id) ===
            vec[1, 2, 3],
        'whereRelation with an operator',
    );
    invariant(
        await $q()->where(#id, 4)
            ->orWhereRelation(#posts, #title, 'Alpha', Hacklar\Comparison::EQ)
            ->pluck(#id) ===
            vec[1, 4],
        'orWhereRelation',
    );
    invariant(
        await $q()->whereDoesntHaveRelation(
            #posts,
            #title,
            'Alpha',
            Hacklar\Comparison::EQ,
        )
            ->pluck(#id) ===
            vec[2, 3, 4],
        'whereDoesntHaveRelation',
    );
    invariant(
        await $q()->where(#id, 1)
            ->orWhereDoesntHaveRelation(
                #posts,
                #title,
                'Followed',
                Hacklar\Comparison::EQ,
            )
            ->pluck(#id) ===
            vec[1, 3, 4],
        'orWhereDoesntHaveRelation',
    );
    $owner = await Models\Users::query($db)->findOrFail(1);
    invariant(
        await $owner->posts()
            ->when(true, ($query, $_) ==> $query->where(#title, 'Alpha'))
            ->count() ===
            1,
        'relations are conditionable',
    );
}

async function aggregate_projections(
    Hacklar\Executor $connection,
): Awaitable<void> {
    Models\Posts::addGlobalScope(
        'visible',
        $query ==> {
            $query->where(#title, 'Hidden', Hacklar\Comparison::NE);
        },
    );
    Models\Users::addGlobalScope(
        'visible',
        $query ==> {
            $query->where(#score, 10, Hacklar\Comparison::LT);
        },
    );
    $db = new EagerQueryCounter($connection);
    $posts = Models\Users::relation(#posts);
    $following = Models\Users::relation(#following);
    $followingPosts = Models\Users::relation(#followingPosts);
    $profile = Models\Users::relation(#profileNote);
    $links = Models\Users::relation(#linkedNotes);
    $top = Models\Users::relation(#topPost);
    $rating = Models\PostsFields::rating;
    $postId = Models\PostsFields::id;
    $title = Models\PostsFields::title;
    $allFollowing = $following->count(
        'all_following',
        $query ==> $query->withoutGlobalScope('visible'),
    );
    $high = $posts->count(
        'high_rated',
        $query ==> $query->where(#rating, 3.0, Hacklar\Comparison::GT)
            ->orderBy(#title),
    );
    $highest = $top->max($postId, 'highest_visible_id');
    $anyHigh = $posts->exists(
        'has_high_ratings',
        $query ==> $query->where(#rating, 3.0, Hacklar\Comparison::GT),
    );
    $highestRaw = $posts->max(
        $rating,
        'highest_rating',
        $query ==> $query->withoutGlobalScope('visible'),
    );
    $highestTitle = $posts->min(
        $title,
        'later_title',
        $query ==> $query->where(#rating, 3.0, Hacklar\Comparison::GT),
    );
    $highSum = $posts->sum(
        $rating,
        'high_sum',
        $query ==> $query->where(#rating, 3.0, Hacklar\Comparison::GT),
    );
    $highAvg = $posts->avg(
        $rating,
        'high_avg',
        $query ==> $query->where(#rating, 3.0, Hacklar\Comparison::GT),
    );
    $query = Models\Users::query($db)->orderBy(#id)
        ->withCount(
            #posts,
            #following,
            #followingPosts,
            #linkedNotes,
            #profileNote,
            #topPost,
        )
        ->withExists(#posts)
        ->withMin(#posts, $title)
        ->withMax(#posts, $rating)
        ->withSum(#posts, $rating)
        ->withAvg(#posts, $rating)
        ->withAggregate(
            $high,
            $allFollowing,
            $highest,
            $anyHigh,
            $highestRaw,
            $highestTitle,
            $highSum,
            $highAvg,
        );
    $sql = $query->toSql();
    invariant(
        !C\is_empty($sql->bindings()),
        'Related scopes compile with bound values',
    );
    $seen = new \HH\Lib\Ref<bool>(false);
    Models\Users::retrieved($model ==> {
        if ($model->id === 1)
            $seen->value = $model->getAggregate($posts->count()) === 3;
        return null;
    });
    $models = await $query->get();
    Models\Users::flushEventListeners();
    $owner = $models[0];
    $empty = $models[2];
    invariant(
        $db->queries === 1 &&
            $seen->value &&
            Vec\map($models, $model ==> $model->id) === vec[1, 2, 4] &&
            !$owner->relationLoaded(#posts) &&
            $owner->isClean(),
        'One projection query keeps parent cardinality and hydrates before the retrieved event',
    );
    invariant(
        $owner->getAggregate($posts->count()) === 3 &&
            $owner->getAggregate($following->count()) === 1 &&
            $owner->getAggregate($allFollowing) === 2 &&
            $owner->getAggregate($followingPosts->count()) === 2 &&
            $owner->getAggregate($links->count()) === 1 &&
            $owner->getAggregate($profile->count()) === 1 &&
            $owner->getAggregate($top->count()) === 1 &&
            $owner->getAggregate($highest) === 12 &&
            $owner->getAggregate($high) === 1 &&
            $owner->getAggregate($anyHigh) &&
            $owner->getAggregate($posts->min($title)) === 'Alpha' &&
            $owner->getAggregate($posts->max($rating)) === 5.0 &&
            $owner->getAggregate($highestRaw) === 8.0 &&
            $owner->getAggregate($highestTitle) === 'Victor' &&
            (float)$owner->getAggregate($posts->sum($rating)) === 7.0 &&
            (float)$owner->getAggregate($highSum) === 5.0 &&
            $owner->getAggregate($posts->avg($rating)) === 3.5 &&
            $owner->getAggregate($highAvg) === 5.0,
        'Aggregates respect target scopes, explicit filters, self-pivots, through links, discriminator and ranked winners',
    );
    $values = $owner->toArray();
    $emptyValues = $empty->toArray();
    invariant(
        ($values['posts_exists'] ?? null) === true &&
            ($values['top_post_count'] ?? null) === 1 &&
            ($emptyValues['posts_exists'] ?? null) === false &&
            $empty->getAggregate($posts->count()) === 0 &&
            $empty->getAggregate($posts->avg($rating)) is null &&
            $empty->getAggregate($posts->sum($rating)) is null &&
            $empty->getAggregate($posts->min($title)) is null,
        'Exists serializes as a boolean and empty aggregates preserve SQL defaults',
    );
    $owner->setHidden(vec['high_rated']);
    invariant(
        !C\contains_key($owner->toArray(), 'high_rated'),
        'Aggregate aliases respect visibility',
    );

    $page = await (clone $query)->paginate(1, 'page', 2);
    $simple = await (clone $query)->simplePaginate(1, 'page', 2);
    $first = await (clone $query)->cursorPaginate(1);
    $second =
        await (clone $query)->cursorPaginate(1, 'cursor', $first->nextCursor());
    invariant(
        $page->total() === 3 &&
            $page->items()[0]->id === 2 &&
            $page->items()[0]->getAggregate($posts->count()) === 1 &&
            $simple->items()[0]->getAggregate($posts->count()) === 1 &&
            $first->items()[0]->getAggregate($posts->count()) === 3 &&
            $second->items()[0]->getAggregate($posts->count()) === 1,
        'Offset and cursor pagination retain projections and use parent cardinality',
    );

    $author = Models\Posts::relation(#author);
    $authorFollower = Models\Posts::relation(#authorFollower);
    $post = await Models\Posts::query($db)->where(#id, 20)
        ->withCount(#author, #authorFollower)
        ->firstOrFail();
    invariant(
        $post->getAggregate($author->count()) === 1 &&
            $post->getAggregate($authorFollower->count()) === 1,
        'Belongs-to and has-one-through use their generated key directions',
    );
    $grouped = await Models\Posts::query($db)->orderBy(#id)
        ->withCount(#author)
        ->firstPerGroup(#user_id);
    invariant(
        $grouped[0]->getAggregate($author->count()) === 1,
        'Ranked parent queries project aggregates',
    );

    await $owner->update(shape('name' => 'Updated'));
    invariant(
        $owner->getAggregate($posts->count()) === 3 && $owner->isClean(),
        'Partial writes preserve the projected snapshot',
    );
    $owner->bio = 'Saved';
    invariant(
        await $owner->save(),
        'Whole model save uses only writable schema columns',
    );
    invariant(
        !C\contains_key($owner->toArray(), 'posts_count') && $owner->isClean(),
        'Full reload clears projection snapshots',
    );
    $refreshed =
        await Models\Users::query($db)->withCount(#posts)->findOrFail(1);
    invariant(
        $refreshed->getAggregate($posts->count()) === 3,
        'Read projects the current snapshot',
    );
    await $refreshed->refresh();
    invariant(
        !C\contains_key($refreshed->toArray(), 'posts_count'),
        'Refresh clears projections',
    );
    $saved = await Models\Users::findOrFail(1, $db);
    invariant(
        $saved->name === 'Updated' && $saved->bio === 'Saved',
        'The attached model remains writable',
    );
}

async function polymorphic_eager_counts(
    Hacklar\Executor $connection,
): Awaitable<void> {
    await Models\Notes::insertMany(
        vec[
            shape(
                'id' => 53,
                'body' => 'Pinned',
                'subject_type' => 'post',
                'subject_id' => 10,
            ),
            shape(
                'id' => 54,
                'body' => 'Other',
                'subject_type' => 'post',
                'subject_id' => 10,
            ),
            shape(
                'id' => 55,
                'body' => 'Empty owner',
                'subject_type' => 'member',
                'subject_id' => 4,
            ),
            shape(
                'id' => 56,
                'body' => 'Hidden target',
                'subject_type' => 'post',
                'subject_id' => 11,
            ),
            shape(
                'id' => 57,
                'body' => 'No target',
                'subject_type' => null,
                'subject_id' => null,
            ),
        ],
        $connection,
    );
    $db = new EagerQueryCounter($connection);
    $subject = Models\Notes::relation(#subject);
    $author = Models\Posts::relation(#author);
    $profile = Models\Users::relation(#profileNote);
    $postTarget = (?Models\NotesSubject $value) ==>
        $value is Models\NotesSubjectPost ? $value->model : null;
    $memberTarget = (?Models\NotesSubject $value) ==>
        $value is Models\NotesSubjectMember ? $value->model : null;
    $postNotes = Models\Posts::relation(#notes);
    $notes = $postNotes->count();
    $pinned = $postNotes->count(
        'pinned_notes',
        $query ==> $query->where(#body, 'Pinned'),
    );
    $earlier = $postNotes->count('earlier');
    $following = Models\Users::relation(#followingPosts)->count();
    $plan = $subject->morphWithCount(
        shape('post' => vec[$earlier], 'member' => vec[$following]),
    )
        ->morphWithCount(shape('post' => vec[$notes, $pinned]));
    $rows = await Models\Notes::query($db)->orderBy(#id)
        ->withEager(
            $subject,
            $subject->morphWith($postTarget, $author),
            $plan->morphWith($memberTarget, $profile),
        )
        ->get();
    $owner = $memberTarget($rows[0]->getRelation(#subject)) as nonnull;
    $post = $postTarget($rows[2]->getRelation(#subject)) as nonnull;
    $duplicate = $postTarget($rows[3]->getRelation(#subject)) as nonnull;
    $empty = $memberTarget($rows[4]->getRelation(#subject)) as nonnull;
    invariant(
        $db->queries === 5 &&
            C\count($rows) === 7 &&
            $post->getAggregate($notes) === 2 &&
            $post->getAggregate($pinned) === 1 &&
            !C\contains_key($post->toArray(), 'earlier') &&
            $owner->getAggregate($following) === 2 &&
            $empty->getAggregate($following) === 0 &&
            \spl_object_hash($post) === \spl_object_hash($duplicate) &&
            \spl_object_hash($post->getConnection()) ===
                \spl_object_hash($db) &&
            $post->getRelation(#author)?->id === 1 &&
            $owner->getRelation(#profileNote)?->id === 51 &&
            !$post->relationLoaded(#notes),
        'Counts join the per-type target queries, preserve shared attachments and coexist with nested loads',
    );
    invariant(
        $rows[1]->relationLoaded(#subject) &&
            $rows[1]->getRelation(#subject) is null &&
            $rows[5]->getRelation(#subject) is null &&
            $rows[6]->getRelation(#subject) is null,
        'Missing, scoped out and absent targets stay loaded null',
    );

    $before = $db->queries;
    await $rows[2]->loadMissingEager($subject, $plan);
    invariant(
        $db->queries === $before &&
            \spl_object_hash(
                $postTarget($rows[2]->getRelation(#subject)) as nonnull,
            ) ===
                \spl_object_hash($post),
        'Loading missing relations keeps the counted cached target',
    );
    await $rows[2]->refresh();
    $bare = $postTarget($rows[2]->getRelation(#subject)) as nonnull;
    invariant(
        $db->queries === $before + 2 &&
            !C\contains_key($bare->toArray(), 'notes_count'),
        'Refreshing uses the canonical relation label and clears old projections',
    );
    await $rows[2]->loadEager($subject, $plan);
    $counted = $postTarget($rows[2]->getRelation(#subject)) as nonnull;
    invariant(
        $db->queries === $before + 3 && $counted->getAggregate($notes) === 2,
        'An explicit model load projects counts with one query for its target',
    );

    await $rows[2]->loadEager(
        $plan,
        $subject->morphWithCount(shape('post' => vec[$earlier])),
    );
    $latest = $postTarget($rows[2]->getRelation(#subject)) as nonnull;
    invariant(
        $db->queries === $before + 4 &&
            $latest->getAggregate($earlier) === 2 &&
            !C\contains_key($latest->toArray(), 'notes_count'),
        'The latest independent projection takes precedence in the same load',
    );
}

async function polymorphic_eager_constraints(
    Hacklar\Executor $connection,
): Awaitable<void> {
    await Models\Notes::insert(
        shape(
            'id' => 58,
            'body' => 'Excluded post',
            'subject_type' => 'post',
            'subject_id' => 12,
        ),
        $connection,
    );
    $db = new EagerQueryCounter($connection);
    $subject = Models\Notes::relation(#subject);
    $author = Models\Posts::relation(#author);
    $profile = Models\Users::relation(#profileNote);
    $notes = Models\Posts::relation(#notes)->count();
    $postTarget = (?Models\NotesSubject $value) ==>
        $value is Models\NotesSubjectPost ? $value->model : null;
    $memberTarget = (?Models\NotesSubject $value) ==>
        $value is Models\NotesSubjectMember ? $value->model : null;
    $calls = new \HH\Lib\Ref(vec[]);
    $initial = $subject->constrain(shape(
        'post' => (Models\PostsQuery $query) ==> {
            $calls->value[] = 'earlier post';
            $query->where(#id, 12);
        },
        'member' => (Models\UsersQuery $query) ==> {
            $calls->value[] = 'member';
            $query->where(#id, 1);
        },
    ));
    $plan = $initial->morphWithCount(shape('post' => vec[$notes]))
        ->constrain(shape(
            'post' => (Models\PostsQuery $query) ==> {
                $calls->value[] = 'post';
                $query->where(#title, 'Alpha');
            },
        ));
    $rows = await Models\Notes::query($db)->orderBy(#id)
        ->withEager(
            $subject,
            $subject->morphWith($postTarget, $author),
            $plan->morphWith($memberTarget, $profile),
        )
        ->get();
    $post = $postTarget($rows[2]->getRelation(#subject)) as nonnull;
    $duplicate = $postTarget($rows[3]->getRelation(#subject)) as nonnull;
    $member = $memberTarget($rows[0]->getRelation(#subject)) as nonnull;
    invariant(
        $db->queries === 5 &&
            $calls->value === vec['member', 'post'] &&
            $post->id === 10 &&
            $post->getAggregate($notes) === 2 &&
            $post->getRelation(#author)?->id === 1 &&
            \spl_object_hash($post) === \spl_object_hash($duplicate) &&
            $member->id === 1 &&
            $member->getRelation(#profileNote)?->id === 51,
        'Per-type constraints compose with projections and shared nested paths in a single query per target type',
    );
    foreach (vec[1, 4, 5, 6, 7] as $index) {
        invariant(
            $rows[$index]->relationLoaded(#subject) &&
                $rows[$index]->getRelation(#subject) is null,
            'Filtered, scoped and absent targets are cached as null',
        );
    }

    await $rows[7]->loadMissingEager($subject);
    invariant($db->queries === 5, 'A constrained null stays loaded');
    await $rows[7]->loadEager($initial);
    invariant(
        $calls->value === vec['member', 'post', 'earlier post'] &&
            $postTarget($rows[7]->getRelation(#subject))?->id === 12,
        'A newer selection leaves the original plan intact',
    );
    await $rows[5]->loadEager(
        $subject->constrain(shape(
            'post' => (Models\PostsQuery $query) ==>
                $query->withoutGlobalScope('visible'),
        )),
    );
    invariant(
        $postTarget($rows[5]->getRelation(#subject))?->id === 11,
        'A typed per-target constraint may change global scope selection',
    );
    await $rows[5]->refresh();
    invariant(
        $rows[5]->relationLoaded(#subject) &&
            $rows[5]->getRelation(#subject) is null,
        'Refresh uses the canonical polymorphic relation',
    );
}

async function polymorphic_constraint_batches(
    Hacklar\Executor $connection,
): Awaitable<void> {
    $db = new EagerQueryCounter($connection);
    $keys = vec[10];
    for ($key = 1000; $key < 1249; ++$key)
        $keys[] = $key;
    $keys[] = 12;
    $models = Vec\map(
        $keys,
        $key ==> new Models\Notes($db, shape(
            'id' => $key,
            'body' => 'Batched owner',
            'subject_type' => 'post',
            'subject_id' => $key,
        )),
    );
    $calls = new \HH\Lib\Ref(0);
    $loaded = await Models\Notes::loadSubject($db, $models, shape(
        'post' => (Models\PostsQuery $query) ==> {
            $calls->value++;
            $query->anyOf($group ==> $group->where(#id, 10)->where(#id, 12));
        },
    ));
    $first = $loaded[10] ?? null;
    $last = $loaded[12] ?? null;
    invariant(
        $calls->value === 1 &&
            $db->queries === 2 &&
            C\count($loaded) === 251 &&
            $first is Models\NotesSubjectPost &&
            $first->model->id === 10 &&
            $last is Models\NotesSubjectPost &&
            $last->model->id === 12 &&
            C\contains_key($loaded, 1000) &&
            $loaded[1000] is null,
        'One configured target query is cloned for each chunk and matches only its requested owners',
    );
}
