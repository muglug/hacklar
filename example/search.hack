namespace App;

use namespace Lara;
use namespace App\Models;
use namespace HH\Lib\{Dict, Str, Vec};

function directoryIndex(Lara\Executor $db): ?Lara\SearchIndex {
    $name = setting('SEARCH_ENGINE', 'database');
    if ($name === 'database') return null;
    if ($name === 'semantic' || $name === 'hybrid') {
        $url = setting('SEARCH_EMBEDDING_URL', '');
        $model = setting('SEARCH_EMBEDDING_MODEL', '');
        invariant(
            $url !== '' && $model !== '',
            'Configure the embedding service URL and model',
        );
        $embedder = new Lara\HttpEmbedder(
            new Lara\CurlClient(),
            $url,
            $model,
            setting('SEARCH_EMBEDDING_KEY', ''),
        );
        return new Lara\VectorSearchIndex(
            $db,
            setting('SEARCH_PREFIX', '').'users:'.$model,
            vec['name', 'bio'],
            $text ==> $embedder->embed($text),
            $name === 'hybrid'
                ? async (string $terms, int $limit) ==> Vec\map(
                    await Models\Users::query($db)->search($terms)
                        ->orderBy(#id)
                        ->limit($limit)
                        ->pluck(#id),
                    $id ==> (string)$id,
                )
                : null,
        );
    }
    if ($name === 'discard') return new Lara\DiscardSearchIndex();
    $driver = Lara\SearchDriver::assert($name);
    switch ($driver) {
        case Lara\SearchDriver::MEILI:
            $endpoint = setting('MEILISEARCH_HOST', 'http://127.0.0.1:7700');
            $key = setting('MEILISEARCH_KEY', '');
            break;
        case Lara\SearchDriver::TYPESENSE:
            $endpoint = setting('TYPESENSE_PROTOCOL', 'http').
                '://'.
                setting('TYPESENSE_HOST', '127.0.0.1').
                ':'.
                setting('TYPESENSE_PORT', '8108');
            $key = setting('TYPESENSE_API_KEY', '');
            break;
        case Lara\SearchDriver::TURBOPUFFER:
            $endpoint = setting(
                'TURBOPUFFER_ENDPOINT',
                'https://'.
                setting('TURBOPUFFER_REGION', 'gcp-us-central1').
                '.turbopuffer.com',
            );
            $key = setting('TURBOPUFFER_API_KEY', '');
            break;
    }
    $ranking = Lara\SearchRanking::assert(setting('SEARCH_RANKING', 'text'));
    $vectors = directoryVectors($driver);
    return new Lara\RemoteSearchIndex(
        $driver,
        new Lara\CurlClient(),
        Str\trim_right($endpoint, '/'),
        $key,
        setting('SEARCH_PREFIX', '').'users',
        vec['name', 'bio'],
        $vectors,
        $ranking,
    );
}

function directoryVectors(
    Lara\SearchDriver $driver,
): ?Lara\RemoteSearchVectors {
    $dimensions =
        \Illuminate\Support\Env::integer('SEARCH_EMBEDDING_DIMENSIONS', 0);
    if ($dimensions !== 0) {
        $url = setting('SEARCH_EMBEDDING_URL', '');
        $model = setting('SEARCH_EMBEDDING_MODEL', '');
        invariant(
            $url !== '' && $model !== '',
            'Configure the embedding URL and model for application vectors',
        );
        $embedder = new Lara\HttpEmbedder(
            new Lara\CurlClient(),
            $url,
            $model,
            setting('SEARCH_EMBEDDING_KEY', ''),
        );
        return Lara\RemoteSearchVectors::application(shape(
            'dimensions' => $dimensions,
            'embed' => (string $text) ==> $embedder->embed($text),
        ));
    }
    switch ($driver) {
        case Lara\SearchDriver::MEILI:
            $name = setting('MEILISEARCH_EMBEDDER', '');
            if ($name !== '')
                return Lara\RemoteSearchVectors::engine(shape('name' => $name));
            $source = setting('MEILISEARCH_EMBEDDING_SOURCE', '');
            return $source === ''
                ? null
                : Lara\RemoteSearchVectors::engine(shape(
                    'source' => $source,
                    'model' => setting('MEILISEARCH_EMBEDDING_MODEL', ''),
                    'api_key' => setting('MEILISEARCH_EMBEDDING_API_KEY', ''),
                    'url' => setting('MEILISEARCH_EMBEDDING_URL', ''),
                ));
        case Lara\SearchDriver::TYPESENSE:
            $model = setting('TYPESENSE_EMBEDDING_MODEL', '');
            return $model === ''
                ? null
                : Lara\RemoteSearchVectors::engine(shape(
                    'model' => $model,
                    'api_key' => setting('TYPESENSE_EMBEDDING_API_KEY', ''),
                    'url' => setting('TYPESENSE_EMBEDDING_URL', ''),
                ));
        case Lara\SearchDriver::TURBOPUFFER:
            $model = setting('TURBOPUFFER_EMBEDDING_MODEL', '');
            return $model === ''
                ? null
                : Lara\RemoteSearchVectors::engine(shape('model' => $model));
    }
}

async function directorySearch(
    Lara\Executor $db,
    string $terms,
): Awaitable<vec<Models\UsersSummary>> {
    $index = directoryIndex($db);
    if (
        $index is null ||
        (Str\trim($terms) === '' && !($index is Lara\DiscardSearchIndex))
    )
        return await Models\Users::query($db)->search($terms)
            ->orderBy(#id)
            ->limit(100)
            ->getSummary();
    return await Lara\SearchResults::hydrate(
        await $index->search($terms, 100),
        async (vec<string> $ids) ==> {
            $keys = Vec\map($ids, $id ==> Lara\Value::integer($id));
            $rows = await Models\Users::query($db)->whereIn(#id, $keys)
                ->getSummary();
            return Dict\pull($rows, $r ==> $r, $r ==> (string)$r['id']);
        },
    );
}

async function syncDirectory(
    \Illuminate\Database\Connection $db,
    Lara\SearchIndex $index,
    int $id,
): Awaitable<void> {
    $lock = await \Illuminate\Cache\Lock::acquire(
        $db,
        'search:'.setting('SEARCH_PREFIX', '').'users:'.(string)$id,
        120,
    );
    invariant($lock is nonnull, 'Another worker is indexing this record');
    try {
        $user = await Models\Users::find($db, $id);
        if ($user is null) await $index->remove((string)$id);
        else
            await $index->put(
                (string)$id,
                dict[
                    'name' => $user->getAttribute(#name),
                    'bio' => $user->getAttribute(#bio) ?? '',
                ],
            );
    } finally {
        await $lock->release();
    }
}

function searchableUsers(
    \Illuminate\Database\Connection $db,
    Lara\ReadWriteConnection $models,
    ?(function(): Lara\JobQueue) $resolveQueue = null,
): Models\UsersRecords {
    $records = new Models\UsersRecords($models);
    $index = directoryIndex($db);
    if ($index is nonnull && !($index is Lara\DiscardSearchIndex)) {
        $records->listen(async ($tx, $_event, $old, $new) ==> {
            $ids = keyset[];
            if ($old is nonnull) $ids[] = $old['id'];
            if ($new is nonnull) $ids[] = $new['id'];
            foreach ($ids as $id) {
                if (\Illuminate\Support\Env::flag('SEARCH_QUEUE', true)) {
                    $queue =
                        $resolveQueue is null ? jobs($db) : $resolveQueue();
                    $seconds = \Illuminate\Support\Env::integer(
                        'SEARCH_DEBOUNCE_SECONDS',
                        0,
                    );
                    if ($seconds > 0)
                        await $queue->debounce(
                            $tx,
                            'search.users',
                            (string)$id,
                            (string)$id,
                            $seconds,
                        );
                    else
                        await $queue->enqueue(
                            $tx,
                            'search.users',
                            (string)$id,
                            \time(),
                        );
                } else $tx->afterCommit(() ==> syncDirectory($db, $index, $id));
            }
        });
    }
    return $records;
}

function searchCommands(
    \Illuminate\Console\Application $console,
    \Illuminate\Database\Connection $db,
): void {
    $console->command('search:flush', 0, 0, async $_ ==> {
        $index = directoryIndex($db);
        if ($index is nonnull) await $index->flush();
    });
    $console->command('search:delete-index', 0, 0, async $_ ==> {
        $index = directoryIndex($db);
        if ($index is nonnull) await $index->deleteIndex();
    });
    $console->command('search:index', 0, 0, async $_ ==> {
        $index = directoryIndex($db);
        if ($index is nonnull) await $index->configure();
    });
    $console->command('search:import', 0, 0, async $_ ==> {
        $index = directoryIndex($db);
        if ($index is null) return;
        await $index->configure();
        await Models\Users::query($db)->chunkById(100, async $users ==> {
            foreach ($users as $user)
                await syncDirectory($db, $index, $user->getAttribute(#id));
        });
    });
}
