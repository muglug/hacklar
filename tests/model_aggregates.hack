namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use namespace HH\Lib\{C, Vec};

<<__EntryPoint>>
async function model_relation_aggregate_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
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
        await aggregate_projections($db);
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
    await Models\Users::insertMany($db, vec[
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
    ]);
    await Models\Posts::insertMany($db, vec[
        shape('id' => 10, 'user_id' => 1, 'title' => 'Alpha', 'rating' => 2.0),
        shape('id' => 11, 'user_id' => 1, 'title' => 'Hidden', 'rating' => 8.0),
        shape('id' => 12, 'user_id' => 1, 'title' => 'Victor', 'rating' => 5.0),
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
    ]);
    await Models\Follows::insertMany($db, vec[
        shape('follower_id' => 1, 'followed_id' => 2),
        shape('follower_id' => 1, 'followed_id' => 3),
        shape('follower_id' => 2, 'followed_id' => 1),
    ]);
    await Models\Notes::insertMany($db, vec[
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
    ]);
    await Models\NoteLinks::insertMany($db, vec[
        shape('note_id' => 51, 'linked_type' => 'member', 'linked_id' => 1),
        shape('note_id' => 52, 'linked_type' => 'member', 'linked_id' => 2),
        shape('note_id' => 52, 'linked_type' => 'post', 'linked_id' => 1),
    ]);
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
    $posts = Models\UsersRelations::posts;
    $following = Models\UsersRelations::following;
    $followingPosts = Models\UsersRelations::followingPosts;
    $profile = Models\UsersRelations::profileNote;
    $links = Models\UsersRelations::linkedNotes;
    $top = Models\UsersRelations::topPost;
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
        ->withCount($posts, $following, $followingPosts, $links, $profile, $top)
        ->withExists($posts)
        ->withMin($posts, $title)
        ->withMax($posts, $rating)
        ->withSum($posts, $rating)
        ->withAvg($posts, $rating)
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
            !$owner->relationLoaded($posts) &&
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

    $author = Models\PostsRelations::author;
    $authorFollower = Models\PostsRelations::authorFollower;
    $post = await Models\Posts::query($db)->where(#id, 20)
        ->withCount($author, $authorFollower)
        ->firstOrFail();
    invariant(
        $post->getAggregate($author->count()) === 1 &&
            $post->getAggregate($authorFollower->count()) === 1,
        'Belongs-to and has-one-through use their generated key directions',
    );
    $grouped = await Models\Posts::query($db)->orderBy(#id)
        ->withCount($author)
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
        await Models\Users::query($db)->withCount($posts)->findOrFail(1);
    invariant(
        $refreshed->getAggregate($posts->count()) === 3,
        'Read projects the current snapshot',
    );
    await $refreshed->refresh();
    invariant(
        !C\contains_key($refreshed->toArray(), 'posts_count'),
        'Refresh clears projections',
    );
    $saved = await Models\Users::findOrFail($db, 1);
    invariant(
        $saved->name === 'Updated' && $saved->bio === 'Saved',
        'The attached model remains writable',
    );
}
