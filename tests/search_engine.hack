namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
async function search_engine_test(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $index = \App\directoryIndex($db) as nonnull;
        await $index->configure();
        await $index->configure();
        $connections = new \Illuminate\Database\DatabaseManager();
        $connections->add('default', $db, null);
        $records =
            \App\searchableUsers($db, $connections->connection('default'));
        await $records->create(shape(
            'id' => 761,
            'name' => 'Blue heron',
            'email' => 'hidden@example.test',
        ));
        $jobs = \App\jobs($db);
        invariant(await $jobs->workOne(), 'Indexed committed record');
        $rows = await \App\directorySearch($db, 'heron');
        invariant(
            \HH\Lib\C\count($rows) === 1 && $rows[0]['id'] === 761,
            'Search hydrates model by rank',
        );
        invariant(
            (await $index->search('hidden', 10)) === vec[],
            'Unlisted fields excluded',
        );
        await $records->update(761, shape('name' => 'Otter'));
        invariant(await $jobs->workOne(), 'Update indexed');
        invariant(
            (await $index->search('Otter', 10)) === vec['761'],
            'Updated term found',
        );
        await $records->delete(761);
        invariant(await $jobs->workOne(), 'Deletion indexed');
        invariant(
            (await $index->search('Otter', 10)) === vec[],
            'Deleted record removed',
        );
        await $index->put('762', dict['name' => 'Finch']);
        await $index->flush();
        invariant(
            (await $index->search('Finch', 10)) === vec[],
            'Flush removes indexed documents',
        );
        await $index->deleteIndex();
        await $index->configure();
        await $index->put('763', dict['name' => 'Sparrow']);
        invariant(
            (await $index->search('Sparrow', 10)) === vec['763'],
            'Deleted index can be rebuilt',
        );
        await $index->deleteIndex();
        await remote_vectors_integration();
        await filtered_search_integration();
    } finally {
        await $db->close();
    }
}

async function filtered_search_integration(): Awaitable<void> {
    $driver =
        \Laravel\Search\SearchDriver::assert(\App\setting('SEARCH_ENGINE', ''));
    if ($driver === \Laravel\Search\SearchDriver::MEILI) {
        $endpoint = \App\setting('MEILISEARCH_HOST', 'http://127.0.0.1:7700');
        $key = \App\setting('MEILISEARCH_KEY', '');
    } else {
        $endpoint = \App\setting('TYPESENSE_PROTOCOL', 'http').
            '://'.
            \App\setting('TYPESENSE_HOST', '127.0.0.1').
            ':'.
            \App\setting('TYPESENSE_PORT', '8108');
        $key = \App\setting('TYPESENSE_API_KEY', '');
    }
    $index = new \Laravel\Search\RemoteSearchIndex(
        $driver,
        new Hacklar\CurlClient(),
        $endpoint,
        $key,
        \App\setting('SEARCH_PREFIX', '').'filters',
        vec['name'],
        null,
        \Laravel\Search\SearchRanking::TEXT,
        dict[
            'category' => shape(
                'type' => \Laravel\Search\SearchAttributeType::TEXT,
                'filterable' => true,
            ),
            'visibility' => shape(
                'type' => \Laravel\Search\SearchAttributeType::BOOLEAN,
                'filterable' => true,
            ),
            'score' => shape(
                'type' => \Laravel\Search\SearchAttributeType::INTEGER,
                'filterable' => true,
                'sortable' => true,
            ),
            'distance' => shape(
                'type' => \Laravel\Search\SearchAttributeType::DECIMAL,
                'filterable' => true,
            ),
        ],
    );
    $coast = 'Coast, shore (North)';
    await $index->deleteIndex();
    try {
        await $index->configure();
        await $index->configure();
        await $index->putRecord('a', dict[
            'name' => 'sea',
            'category' => $coast,
            'score' => 8,
            'visibility' => true,
            'distance' => 2.1,
        ]);
        await $index->putRecord('b', dict[
            'name' => 'ocean',
            'category' => $coast,
            'score' => 12,
            'visibility' => true,
            'distance' => 4.3,
        ]);
        await $index->putRecord('c', dict[
            'name' => 'shore',
            'category' => $coast,
            'score' => 20,
            'visibility' => false,
            'distance' => 1.9,
        ]);
        await $index->putRecord('d', dict[
            'name' => 'wave',
            'category' => 'Mountain',
            'score' => 30,
            'visibility' => true,
            'distance' => 1.0,
        ]);
        $visible = vec[
            shape(
                'field' => 'category',
                'operator' => \Laravel\Search\SearchOperator::IN,
                'value' => vec[$coast, 'Island'],
            ),
            shape(
                'field' => 'visibility',
                'operator' => \Laravel\Search\SearchOperator::EQ,
                'value' => true,
            ),
            shape(
                'field' => 'score',
                'operator' => \Laravel\Search\SearchOperator::GE,
                'value' => 8,
            ),
            shape(
                'field' => 'distance',
                'operator' => \Laravel\Search\SearchOperator::LT,
                'value' => 5.0,
            ),
        ];
        $constraints = shape(
            'filters' => $visible,
            'orders' => vec[
                shape(
                    'field' => 'score',
                    'direction' => Hacklar\Direction::DESC,
                ),
            ],
        );
        invariant(
            await $index->search('', 10, dict[], $constraints) ===
                vec['b', 'a'],
            'Typed membership, Boolean, and numeric filters narrow ordered results',
        );
        $load = async (vec<string> $_ids) ==>
            dict['a' => 'Sea', 'b' => 'Ocean'];
        $first =
            await $index->simplePaginate('', 1, 1, $load, dict[], $constraints);
        $second =
            await $index->simplePaginate('', 2, 1, $load, dict[], $constraints);
        invariant(
            $first === shape('data' => vec['Ocean'], 'has_more' => true) &&
                $second === shape('data' => vec['Sea'], 'has_more' => false),
            'Filtered pages retain rank within the matching provider window',
        );
        await $index->putRecord('b', dict['name' => 'ocean', 'score' => 12]);
        invariant(
            await $index->search('', 10, dict[], $constraints) === vec['a'],
            'An upsert clears omitted typed fields',
        );
    } finally {
        await $index->deleteIndex();
    }
}

async function remote_vectors_integration(): Awaitable<void> {
    $driver =
        \Laravel\Search\SearchDriver::assert(\App\setting('SEARCH_ENGINE', ''));
    if ($driver === \Laravel\Search\SearchDriver::MEILI) {
        $endpoint = \App\setting('MEILISEARCH_HOST', 'http://127.0.0.1:7700');
        $key = \App\setting('MEILISEARCH_KEY', '');
    } else {
        $endpoint = \App\setting('TYPESENSE_PROTOCOL', 'http').
            '://'.
            \App\setting('TYPESENSE_HOST', '127.0.0.1').
            ':'.
            \App\setting('TYPESENSE_PORT', '8108');
        $key = \App\setting('TYPESENSE_API_KEY', '');
    }
    $vectors = \Laravel\Search\RemoteSearchVectors::application(shape(
        'dimensions' => 2,
        'embed' => async (string $terms) ==>
            $terms === 'ocean' || $terms === 'coast'
                ? vec[1.0, 0.0]
                : vec[0.0, 1.0],
        'document' => (dict<string, string> $fields) ==>
            $fields['category'] ?? '',
    ));
    $index = new \Laravel\Search\RemoteSearchIndex(
        $driver,
        new Hacklar\CurlClient(),
        $endpoint,
        $key,
        \App\setting('SEARCH_PREFIX', '').'vectors',
        vec['name', 'category'],
        $vectors,
        \Laravel\Search\SearchRanking::SEMANTIC,
    );
    await $index->deleteIndex();
    try {
        await $index->configure();
        await $index->configure();
        await $index->put(
            'near',
            dict['name' => 'sea shore', 'category' => 'coast'],
        );
        await $index->put(
            'far',
            dict['name' => 'mountain ocean trail', 'category' => 'mountains'],
        );
        invariant(
            await $index->search('ocean', 5, dict['min_similarity' => 0.75]) ===
                vec['near'],
            'Native vector search finds a concept without a matching term',
        );
        $reply = await $index->raw('ocean', 5, dict['min_similarity' => 0.75]);
        if ($driver === \Laravel\Search\SearchDriver::MEILI) {
            invariant(
                ($reply['semanticHitCount'] ?? null) === 1,
                'Meilisearch response',
            );
        } else {
            $searches = ($reply['results'] ?? null) as vec<_>;
            $search = ($searches[0] ?? null) as dict<_, _>;
            invariant(($search['found'] ?? null) === 1, 'Typesense response');
        }
        $hybrid = await $index->search('ocean', 5, dict['ranking' => 'hybrid']);
        invariant(
            \HH\Lib\C\contains($hybrid, 'near') &&
                \HH\Lib\C\contains($hybrid, 'far'),
            'Hybrid ranking combines both lists',
        );
        await $index->put('near', dict['name' => 'sea shore']);
        $cleared =
            await $index->search('ocean', 5, dict['min_similarity' => 0.75]);
        invariant(
            $cleared === vec[],
            'Blank document input clears the vector: %s',
            \json_encode($cleared) as string,
        );
    } finally {
        await $index->deleteIndex();
    }
}
