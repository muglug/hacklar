namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str};

<<__EntryPoint>>
async function search_test(): Awaitable<void> {
    $client = new Hacklar\Testing\FakeHttpClient($r ==> {
        $body = $r['body'] ?? '';
        invariant(
            ($r['headers']['Authorization'] ?? '') === 'Bearer test',
            'Backend authorization',
        );
        if (Str\ends_with($r['url'], '/query')) {
            invariant(
                Str\contains($body, 'BM25') && Str\contains($body, 'filters'),
                'Rank and native search options',
            );
            return shape('status' => 200, 'body' => '{"rows":[{"id":"7"}]}');
        }
        invariant(
            !Str\contains($body, 'private@example.org'),
            'Unindexed attributes stay private',
        );
        return shape('status' => 200, 'body' => '{}');
    });
    $index = new \Laravel\Search\RemoteSearchIndex(
        \Laravel\Search\SearchDriver::TURBOPUFFER,
        $client,
        'https://host.invalid',
        'test',
        'records',
        vec['name'],
    );
    await $index->put(
        '7',
        dict['name' => 'Example', 'email' => 'private@example.org'],
    );
    invariant(
        (
            await $index->search(
                'Example',
                10,
                dict['filters' => vec['name', 'Eq', 'Example']],
            )
        ) ===
            vec['7'],
        'Ranked IDs',
    );
    await $index->remove('7');
    invariant(
        \HH\Lib\C\count($client->sent()) === 3,
        'Write, query and delete',
    );
    $discard = new \Laravel\Search\DiscardSearchIndex();
    invariant(
        (await $discard->search('ignored', 1, dict[])) === vec[],
        'Discard finds nothing',
    );
    await remote_embedding_protocol_test();
    await typed_filter_protocol_test();
    invariant(
        await \Laravel\Search\SearchResults::hydrate(
            vec['3', 'missing', '1', '3'],
            async (vec<string> $ids) ==> {
                invariant(
                    $ids === vec['3', 'missing', '1'],
                    'Load each ID once',
                );
                return dict[
                    '1' => 'one',
                    '3' => 'three',
                    'excluded' => 'elsewhere',
                ];
            },
        ) ===
            vec['three', 'one'],
        'Hydration preserves search rank and omits stale or unrequested rows',
    );
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $semantic = new \Laravel\Search\VectorSearchIndex(
            $db,
            'places',
            vec['label'],
            async $text ==> $text === 'sea' ? vec[0.0, 1.0] : vec[1.0, 0.0],
        );
        await $semantic->put('water', dict['label' => 'sea']);
        await $semantic->put('land', dict['label' => 'mountain']);
        invariant(
            (
                await $semantic->search(
                    'sea',
                    10,
                    dict['min_similarity' => 0.1],
                )
            ) ===
                vec['water'],
            'Cosine ranking and threshold',
        );
        $hybrid = new \Laravel\Search\VectorSearchIndex(
            $db,
            'places',
            vec['label'],
            async $_ ==> vec[0.0, 1.0],
            async ($_query, $_limit) ==> vec['land', 'water', 'cloud'],
        );
        invariant(
            (await $hybrid->search('sea', 3, dict['min_similarity' => 0.1])) ===
                vec['water', 'land', 'cloud'],
            'Hybrid ranking combines matching lists',
        );
        invariant(
            (await $hybrid->search('sea', 1, dict['text_weight' => 0])) ===
                vec['water'],
            'Semantic weight only',
        );
        await $semantic->remove('water');
        invariant(
            (
                await $semantic->search(
                    'sea',
                    10,
                    dict['min_similarity' => 0.1],
                )
            ) ===
                vec[],
            'Vector removed',
        );
    } finally {
        await $db->close();
    }

}

async function remote_embedding_protocol_test(): Awaitable<void> {
    $client = new Hacklar\Testing\FakeHttpClient($request ==> {
        $path = $request['url'];
        $body = $request['body'] ?? '';
        if (Str\ends_with($path, '/query')) {
            if (Str\contains($body, '"queries"')) {
                invariant(
                    Str\contains($body, '["RRF",{"weights":[1,2]}]') &&
                        Str\contains($body, '["Embed","sea"]') &&
                        Str\contains($body, '"BM25"'),
                    'Turbopuffer embeds and fuses both rankings with weights',
                );
                if (Str\contains($body, '"top_k":10000')) {
                    invariant(
                        !Str\contains($body, '"offset"'),
                        'Paginate after fusion',
                    );
                    return shape(
                        'status' => 200,
                        'body' =>
                            '{"results":[{"rows":[{"id":"a"},{"id":"b"},{"id":"c"}]}]}',
                    );
                }
                return shape(
                    'status' => 200,
                    'body' => '{"results":[{"rows":[{"id":"near"}]}]}',
                );
            }
            invariant(
                Str\contains(
                    $body,
                    '["embedding_input","ANN",["Embed","sea"]]',
                ),
                'Turbopuffer engine embedding query',
            );
            return shape('status' => 200, 'body' => '{"rows":[{"id":"near"}]}');
        }
        if (Str\ends_with($path, '/multi_search')) {
            invariant(
                Str\contains($body, '"query_by":"name,embedding"') &&
                    Str\contains($body, '"prefix":"true,false"') &&
                    Str\contains($body, '"query_by_weights":"2,0"') &&
                    Str\contains(
                        $body,
                        '"vector_query":"embedding:([], k: 1000, alpha: 0.5',
                    ),
                'Typesense includes lexical and generated embedding fields',
            );
            return shape(
                'status' => 200,
                'body' => '{"results":[{"hits":[{"document":{"id":"near"}}]}]}',
            );
        }
        if (Str\ends_with($path, '/search')) {
            invariant(
                Str\contains(
                    $body,
                    '"hybrid":{"embedder":"external","semanticRatio":1}',
                ) &&
                    !Str\contains($body, '"vector":'),
                'Meilisearch named embedder generates the query vector',
            );
            return shape('status' => 200, 'body' => '{"hits":[{"id":"near"}]}');
        }
        return shape('status' => 200, 'body' => '{}');
    });
    $puffer = new \Laravel\Search\RemoteSearchIndex(
        \Laravel\Search\SearchDriver::TURBOPUFFER,
        $client,
        'https://host.invalid',
        '',
        'places',
        vec['name'],
        \Laravel\Search\RemoteSearchVectors::engine(
            shape('model' => 'openai/text-embedding-3-small'),
        ),
        \Laravel\Search\SearchRanking::HYBRID,
    );
    await $puffer->configure();
    await $puffer->put(
        'near',
        dict['name' => 'ocean', 'private' => 'excluded'],
    );
    $sent = $client->sent();
    $schema = $sent[0]['body'] ?? '';
    $model = \json_encode('openai/text-embedding-3-small') as string;
    invariant(
        Str\contains($schema, '"id":"string"') &&
            Str\contains($schema, '"embed":'.$model),
        'Turbopuffer namespace config advertises its embedding model',
    );
    invariant(
        Str\contains($sent[1]['body'] ?? '', '"embedding_input":"ocean"') &&
            !Str\contains($sent[1]['body'] ?? '', 'excluded'),
        'Only declared fields enter the engine embedding input',
    );
    invariant(
        await $puffer->search('sea', 10, dict['semantic_weight' => 2]) ===
            vec['near'],
        'Turbopuffer native hybrid result',
    );
    invariant(
        (await $puffer->raw('sea', 10, dict['semantic_weight' => 2])) ===
            dict['results' => vec[dict['rows' => vec[dict['id' => 'near']]]]],
        'Turbopuffer raw result preserves the multi-query response',
    );
    invariant(
        await $puffer->simplePaginate(
            'sea',
            2,
            1,
            async (vec<string> $_ids) ==> dict['b' => 'second'],
            dict['semantic_weight' => 2],
        ) ===
            shape('data' => vec['second'], 'has_more' => true),
        'Hybrid pagination uses the combined ranking',
    );
    invariant(
        await $puffer->search('sea', 10, dict['text_weight' => 0]) ===
            vec['near'],
        'Zero lexical weight uses vector search',
    );
    $manual = \Laravel\Search\RemoteSearchVectors::application(shape(
        'dimensions' => 2,
        'embed' => async (string $_) ==> vec[1.0, 0.0],
    ));
    invariant(
        await $manual->record(
            \Laravel\Search\SearchDriver::TURBOPUFFER,
            dict['name' => ''],
        ) ===
            dict['embedding' => vec[0.0, 0.0]],
        'Turbopuffer still needs a vector for blank document input',
    );
    $type = new \Laravel\Search\RemoteSearchIndex(
        \Laravel\Search\SearchDriver::TYPESENSE,
        $client,
        'https://host.invalid',
        '',
        'places',
        vec['name'],
        \Laravel\Search\RemoteSearchVectors::engine(
            shape('model' => 'ts/all-MiniLM-L12-v2'),
        ),
        \Laravel\Search\SearchRanking::HYBRID,
    );
    invariant(
        await $type->search('sea', 10, dict['query_by_weights' => vec['2']]) ===
            vec['near'],
        'Typesense native hybrid result',
    );
    $meili = new \Laravel\Search\RemoteSearchIndex(
        \Laravel\Search\SearchDriver::MEILI,
        $client,
        'https://host.invalid',
        '',
        'places',
        vec['name'],
        \Laravel\Search\RemoteSearchVectors::engine(
            shape('name' => 'external'),
        ),
        \Laravel\Search\SearchRanking::TEXT,
    );
    invariant(
        await $meili->search('sea', 10, dict['ranking' => 'semantic']) ===
            vec['near'],
        'Meilisearch native semantic result',
    );
}

async function typed_filter_protocol_test(): Awaitable<void> {
    $client = new Hacklar\Testing\FakeHttpClient($request ==> {
        $body = $request['body'] ?? '';
        if (Str\ends_with($request['url'], '/query')) {
            invariant(
                Str\contains(
                    $body,
                    '"filters":["And",[["public","Eq",true],["score","Gte",2]]]',
                ) &&
                    Str\contains(
                        $body,
                        '"rank_by":[["score","desc"],["id","asc"]]',
                    ),
                'Turbopuffer typed constraints produce native array expressions',
            );
            return shape('status' => 200, 'body' => '{"rows":[{"id":"near"}]}');
        }
        invariant(
            !Str\contains($body, 'private'),
            'Unlisted typed values are excluded',
        );
        return shape('status' => 200, 'body' => '{}');
    });
    $index = new \Laravel\Search\RemoteSearchIndex(
        \Laravel\Search\SearchDriver::TURBOPUFFER,
        $client,
        'https://host.invalid',
        '',
        'typed_fields',
        vec['name'],
        null,
        \Laravel\Search\SearchRanking::TEXT,
        dict[
            'id' => shape(
                'type' => \Laravel\Search\SearchAttributeType::TEXT,
                'sortable' => true,
            ),
            'public' => shape(
                'type' => \Laravel\Search\SearchAttributeType::BOOLEAN,
                'filterable' => true,
            ),
            'score' => shape(
                'type' => \Laravel\Search\SearchAttributeType::INTEGER,
                'filterable' => true,
                'sortable' => true,
            ),
        ],
    );
    await $index->configure();
    await $index->putRecord('near', dict[
        'name' => 'Coast',
        'public' => true,
        'score' => 5,
        'email' => 'private@example.test',
    ]);
    invariant(
        await $index->search('', 10, dict[], shape(
            'filters' => vec[
                shape(
                    'field' => 'public',
                    'operator' => \Laravel\Search\SearchOperator::EQ,
                    'value' => true,
                ),
                shape(
                    'field' => 'score',
                    'operator' => \Laravel\Search\SearchOperator::GE,
                    'value' => 2,
                ),
            ],
            'orders' => vec[
                shape(
                    'field' => 'score',
                    'direction' => Hacklar\Direction::DESC,
                ),
                shape('field' => 'id', 'direction' => Hacklar\Direction::ASC),
            ],
        )) ===
            vec['near'],
        'Turbopuffer typed filters return matching IDs',
    );
    invariant(
        await $index->search('', 10, dict[], shape(
            'filters' => vec[
                shape(
                    'field' => 'score',
                    'operator' => \Laravel\Search\SearchOperator::IN,
                    'value' => vec[],
                ),
            ],
        )) ===
            vec[] &&
            C\count($client->sent()) === 3,
        'Empty membership returns no hits without querying the provider',
    );
    try {
        await $index->search('', 10, dict[], shape(
            'filters' => vec[
                shape(
                    'field' => 'score',
                    'operator' => \Laravel\Search\SearchOperator::EQ,
                    'value' => '5',
                ),
            ],
        ));
    } catch (\HH\InvariantException $error) {
        invariant(
            Str\contains($error->getMessage(), 'expects int'),
            'Filter type error',
        );
        invariant(
            C\count($client->sent()) === 3,
            'Invalid filters never reach the provider',
        );
        return;
    }
    invariant_violation('A numeric filter rejects a string input');
}
