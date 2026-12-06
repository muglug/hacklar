namespace Lara\Test;

use namespace App\Models;
use namespace HH\Lib\C;
use namespace Lara;

<<__EntryPoint>>
async function model_relationship_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        await $db->execute(Lara\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Lara\Sql::raw(
            'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        $owner = await Models\Users::create($db, shape(
            'id' => 1,
            'name' => 'Ada',
            'email' => 'related@example.test',
        ));
        $post = await Models\Posts::create($db, shape(
            'id' => 1,
            'user_id' => 1,
            'title' => 'First',
            'rating' => 1.0,
        ));
        $orphan = await Models\Posts::create($db, shape(
            'id' => 2,
            'user_id' => 99,
            'title' => 'Unmatched',
        ));

        $author = Models\PostsRelations::author;
        invariant(
            !$post->relationLoaded($author),
            'A new instance has an empty cache',
        );
        $ada = await $post->getRelationValue($author);
        invariant(
            $ada?->name === 'Ada' && $post->getRelation($author) === $ada,
            'Lazy loading caches the typed attached model',
        );
        await Models\Users::query($db)->where(#id, 1)
            ->update(shape('name' => 'Bea'));
        invariant(
            (await $post->getRelationValue($author)) === $ada,
            'Lazy access reuses the cached relation after a database change',
        );
        $reloaded = await $post->load($author);
        invariant(
            \spl_object_hash($reloaded) === \spl_object_hash($post) &&
                $post->getRelation($author)?->name === 'Bea',
            'Explicit load refreshes the relation on the same instance',
        );

        invariant(
            (await $orphan->getRelationValue($author)) is null &&
                $orphan->relationLoaded($author) &&
                C\contains_key($orphan->getRelations(), 'author'),
            'A missing belongs-to row is a loaded null',
        );
        $post->setRelation($author, null);
        await $post->loadMissing($author);
        invariant(
            $post->getRelation($author) is null,
            'Load-missing preserves a cached null even when a related row exists',
        );
        $post->unsetRelation($author);
        invariant(
            !$post->relationLoaded($author),
            'Unset evicts a single relation',
        );
        await $post->loadMissing($author);
        invariant(
            $post->getRelation($author)?->name === 'Bea',
            'Missing is reloaded',
        );

        $posts = Models\UsersRelations::posts;
        $top = Models\UsersRelations::topPost;
        $owner->setRelation($posts, vec[]);
        $loaded = await $owner->loadMissing($posts, $top);
        invariant(
            \spl_object_hash($loaded) === \spl_object_hash($owner) &&
                $owner->getRelation($posts) === vec[] &&
                $owner->getRelation($top)?->id === 1,
            'Load-missing preserves an empty to-many cache and loads a missing to-one relation',
        );
        await $owner->load($posts);
        invariant(
            C\count($owner->getRelation($posts)) === 1,
            'Explicit load replaces a cached collection with matching attached models',
        );
        $new = new Models\Users($db);
        await $new->load($posts, $top);
        invariant(
            $new->getRelation($posts) === vec[] &&
                $new->getRelation($top) is null,
            'Eager loading handles a model whose local key is unset',
        );

        $copy = $owner->withoutRelations();
        invariant(
            \spl_object_hash($copy) !== \spl_object_hash($owner) &&
                $copy->id === $owner->id &&
                $copy->getRelations() === dict[] &&
                $owner->relationLoaded($posts) &&
                $owner->relationLoaded($top),
            'Without-relations clears only the returned model copy',
        );
        $fresh = await $owner->fresh();
        invariant(
            $fresh is nonnull && $fresh->getRelations() === dict[],
            'Hydration starts with an empty relation cache',
        );

        await Models\Posts::insert($db, shape(
            'id' => 3,
            'user_id' => 1,
            'title' => 'Highest rated',
            'rating' => 5.0,
        ));
        $owner->unsetRelation($posts);
        $refreshed = await $owner->refresh();
        invariant(
            \spl_object_hash($refreshed) === \spl_object_hash($owner) &&
                $owner->name === 'Bea' &&
                $owner->getRelation($top)?->id === 3 &&
                !$owner->relationLoaded($posts),
            'Refresh updates attributes and re-eager-loads only cached relationships',
        );
        invariant(
            C\count(await $owner->getRelationValue($posts)) === 2,
            'A lazy to-many result contains the matching attached models',
        );
        $owner->unsetRelations();
        invariant(
            $owner->getRelations() === dict[],
            'Unset-relations empties the cache',
        );
        echo "model relationships ok\n";
    } finally {
        await $db->close();
    }
}
