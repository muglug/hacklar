namespace Laravel\Search;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
enum SearchDriver: string {
    MEILI = 'meilisearch';
    TYPESENSE = 'typesense';
    TURBOPUFFER = 'turbopuffer';
}

interface SearchIndex {
    public function flush(): Awaitable<void>;
    public function deleteIndex(): Awaitable<void>;
    public function configure(): Awaitable<void>;
    public function put(
        string $id,
        dict<string, string> $fields,
    ): Awaitable<void>;
    public function remove(string $id): Awaitable<void>;
    public function search(
        string $terms,
        int $limit,
        dict<string, mixed> $options = dict[],
    ): Awaitable<vec<string>>;
}

final class DiscardSearchIndex implements \Laravel\Search\SearchIndex {
    public async function flush(): Awaitable<void> {}
    public async function deleteIndex(): Awaitable<void> {}
    public async function configure(): Awaitable<void> {}
    public async function put(
        string $_id,
        dict<string, string> $_fields,
    ): Awaitable<void> {}
    public async function remove(string $_id): Awaitable<void> {}
    public async function search(
        string $_terms,
        int $_limit,
        dict<string, mixed> $_options = dict[],
    ): Awaitable<vec<string>> {
        return vec[];
    }
}

// Only declared fields enter the index. The application hydrates returned IDs
// from its database so deleted rows and local authorization scopes still apply.
final class RemoteSearchIndex implements \Laravel\Search\SearchIndex {
    private string $root;
    private dict<string, string> $headers;
    private \Laravel\Search\RemoteSearchFields $schema;
    public function __construct(
        private \Laravel\Search\SearchDriver $driver,
        private \Hacklar\HttpClient $http,
        private string $endpoint,
        string $token,
        private string $index,
        private vec<string> $fields,
        private ?\Laravel\Search\RemoteSearchVectors $vectors = null,
        private \Laravel\Search\SearchRanking $ranking =
            \Laravel\Search\SearchRanking::TEXT,
        dict<string, \Laravel\Search\SearchAttribute> $attributes = dict[],
    ) {
        invariant(
            Regex\matches($index, re'/^[a-zA-Z0-9_-]{1,128}$/D') &&
                !C\is_empty($fields),
            'Invalid search index',
        );
        $reserved = keyset['id'];
        if ($vectors is nonnull) {
            switch ($driver) {
                case \Laravel\Search\SearchDriver::MEILI:
                    $reserved[] = '_vectors';
                    break;
                case \Laravel\Search\SearchDriver::TYPESENSE:
                    $reserved[] = \Laravel\Search\RemoteSearchVectors::FIELD;
                    break;
                case \Laravel\Search\SearchDriver::TURBOPUFFER:
                    $reserved[] = \Laravel\Search\RemoteSearchVectors::FIELD;
                    $reserved[] = \Laravel\Search\RemoteSearchVectors::INPUT;
                    break;
            }
        }
        foreach ($fields as $field)
            invariant(
                !C\contains($reserved, $field) &&
                    Regex\matches($field, re'/^[a-zA-Z_][a-zA-Z_0-9]*$/D'),
                'Invalid searchable field',
            );
        $this->schema = new \Laravel\Search\RemoteSearchFields(
            $fields,
            $attributes,
            $reserved,
        );
        invariant(
            $ranking === \Laravel\Search\SearchRanking::TEXT ||
                $vectors is nonnull,
            'Select an embedder for semantic or hybrid search',
        );
        $vectors?->validate($driver);
        $this->root = $driver === \Laravel\Search\SearchDriver::TYPESENSE
            ? '/collections/'.$index
            : (
                $driver === \Laravel\Search\SearchDriver::MEILI
                    ? '/indexes/'.$index
                    : '/v2/namespaces/'.$index
            );
        $this->headers = dict['Content-Type' => 'application/json'];
        if ($token !== '') {
            if ($driver === \Laravel\Search\SearchDriver::TYPESENSE)
                $this->headers['X-TYPESENSE-API-KEY'] = $token;
            else $this->headers['Authorization'] = 'Bearer '.$token;
        }
    }

    private static function object(string $bytes): dict<arraykey, mixed> {
        return $bytes === ''
            ? dict[]
            : \json_decode($bytes, true, 512, \JSON_FB_HACK_ARRAYS)
                as dict<_, _>;
    }
    private async function call(
        string $method,
        string $path,
        mixed $body = null,
        bool $missingOk = false,
    ): Awaitable<dict<arraykey, mixed>> {
        $reply = await $this->http->request(
            $method,
            $this->endpoint.$path,
            $this->headers,
            $body is null ? null : \json_encode($body) as string,
        );
        if ($missingOk && $reply['status'] === 404) return dict[];
        invariant(
            $this->driver !== \Laravel\Search\SearchDriver::TURBOPUFFER ||
                $reply['status'] !== 202,
            'Turbopuffer is still building the search index',
        );
        invariant(
            $reply['status'] >= 200 && $reply['status'] < 300,
            'Search engine returned HTTP %d',
            $reply['status'],
        );
        return self::object($reply['body']);
    }
    private async function waitMeili(
        dict<arraykey, mixed> $task,
        bool $missingOk = false,
    ): Awaitable<void> {
        $id = \Hacklar\Value::integer($task['taskUid'] ?? null);
        $end = \clock_gettime_ns(\CLOCK_MONOTONIC) + 30000000000;
        do {
            $result = await $this->call('GET', '/tasks/'.(string)$id);
            if (($result['status'] ?? null) === 'succeeded') return;
            $error = $result['error'] ?? null;
            $code = $error is dict<_, _> && ($error['code'] ?? null) is string
                ? ($error['code'] ?? '') as string
                : 'unknown';
            if (
                $missingOk &&
                C\contains(
                    keyset['index_not_found', 'document_not_found'],
                    $code,
                )
            ) return;
            invariant(
                ($result['status'] ?? null) === 'enqueued' ||
                    ($result['status'] ?? null) === 'processing',
                'Meilisearch task failed (%s)',
                $code,
            );
            await \HH\Asio\usleep(50000);
        } while (\clock_gettime_ns(\CLOCK_MONOTONIC) < $end);
        throw new \RuntimeException('Meilisearch task timed out');
    }

    private async function deletePath(string $path): Awaitable<void> {
        $task = await $this->call('DELETE', $path, null, true);
        if (
            $this->driver === \Laravel\Search\SearchDriver::MEILI &&
            !C\is_empty($task)
        )
            await $this->waitMeili($task, true);
    }
    public async function flush(): Awaitable<void> {
        switch ($this->driver) {
            case \Laravel\Search\SearchDriver::MEILI:
                await $this->deletePath($this->root.'/documents');
                break;
            case \Laravel\Search\SearchDriver::TYPESENSE:
                await $this->deletePath($this->root.'/documents?truncate=true');
                break;
            case \Laravel\Search\SearchDriver::TURBOPUFFER:
                await $this->deleteIndex();
                break;
        }
    }
    public async function deleteIndex(): Awaitable<void> {
        await $this->deletePath($this->root);
    }
    public async function configure(): Awaitable<void> {
        if ($this->driver === \Laravel\Search\SearchDriver::MEILI) {
            $existing = await $this->call('GET', $this->root, null, true);
            if (C\is_empty($existing))
                await $this->waitMeili(await $this->call(
                    'POST',
                    '/indexes',
                    dict['uid' => $this->index, 'primaryKey' => 'id'],
                ));
            $settings = Dict\merge(
                dict['searchableAttributes' => $this->fields],
                $this->schema->meiliSettings(),
            );
            $embedders =
                $this->vectors?->meiliSettings($this->fields) ?? dict[];
            if (!C\is_empty($embedders)) $settings['embedders'] = $embedders;
            await $this->waitMeili(
                await $this->call('PATCH', $this->root.'/settings', $settings),
            );
        } else if ($this->driver === \Laravel\Search\SearchDriver::TYPESENSE) {
            $existing = await $this->call('GET', $this->root, null, true);
            $fields = $this->schema->typesenseFields();
            $embedding = $this->vectors?->typesenseField($this->fields);
            if ($embedding is nonnull)
                $fields[\Laravel\Search\RemoteSearchVectors::FIELD] =
                    $embedding;
            if (C\is_empty($existing))
                await $this->call(
                    'POST',
                    '/collections',
                    dict['name' => $this->index, 'fields' => vec($fields)],
                );
            else {
                $have = keyset[];
                foreach ((($existing['fields'] ?? vec[]) as vec<_>) as $field) {
                    $current = $field as dict<_, _>;
                    $name = ($current['name'] ?? null) as string;
                    $have[] = $name;
                    $definition = $fields[$name] ?? null;
                    if ($definition is nonnull)
                        $this->schema->verifyTypesenseField(
                            $name,
                            $current,
                            $definition,
                        );
                }
                $new = vec(Dict\filter_keys(
                    $fields,
                    $name ==> !C\contains($have, $name),
                ));
                if (!C\is_empty($new))
                    await $this->call(
                        'PATCH',
                        $this->root,
                        dict['fields' => $new],
                    );
            }
        } else if ($this->vectors is nonnull || $this->schema->declared()) {
            $write = dict[
                'create_namespace' => true,
                'schema' =>
                    Dict\merge(dict['id' => 'string'], $this->pufferSchema()),
            ];
            if ($this->vectors is nonnull)
                $write['distance_metric'] = 'cosine_distance';
            await $this->call('POST', $this->root, $write);
        }
    }
    public async function put(
        string $id,
        dict<string, string> $fields,
    ): Awaitable<void> {
        await $this->putRecord($id, $fields);
    }

    public async function putRecord(
        string $id,
        dict<string, mixed> $fields,
    ): Awaitable<void> {
        $text = dict[];
        foreach ($this->fields as $field) {
            $value = $fields[$field] ?? '';
            invariant(
                $value is string,
                'Searchable field %s must be text',
                $field,
            );
            $text[$field] = $value;
        }
        $doc = Dict\merge(
            dict['id' => $id],
            $text,
            $this->schema->document($fields),
        );
        $vectors = $this->vectors;
        if ($vectors is nonnull)
            $doc =
                Dict\merge($doc, await $vectors->record($this->driver, $text));
        switch ($this->driver) {
            case \Laravel\Search\SearchDriver::MEILI:
                await $this->waitMeili(await $this->call(
                    'POST',
                    $this->root.'/documents?primaryKey=id',
                    vec[$doc],
                ));
                break;
            case \Laravel\Search\SearchDriver::TYPESENSE:
                if (
                    C\contains_key(
                        $doc,
                        \Laravel\Search\RemoteSearchVectors::FIELD,
                    ) &&
                    $doc[\Laravel\Search\RemoteSearchVectors::FIELD] is null
                ) {
                    // Typesense 29 can retain the old ANN entry after upserting a
                    // document without its optional vector. Recreate the text row.
                    await $this->remove($id);
                    unset($doc[\Laravel\Search\RemoteSearchVectors::FIELD]);
                }
                await $this->call(
                    'POST',
                    $this->root.'/documents?action=upsert',
                    $doc,
                );
                break;
            case \Laravel\Search\SearchDriver::TURBOPUFFER:
                $write = dict[
                    'schema' => $this->pufferSchema(),
                    'upsert_rows' => vec[$doc],
                ];
                if ($this->vectors is nonnull)
                    $write['distance_metric'] = 'cosine_distance';
                await $this->call('POST', $this->root, $write);
                break;
        }
    }
    private function pufferSchema(): dict<string, dict<string, mixed>> {
        return Dict\merge(
            $this->schema->pufferSchema(),
            $this->vectors?->pufferSchema() ?? dict[],
        );
    }

    public async function remove(string $id): Awaitable<void> {
        if ($this->driver === \Laravel\Search\SearchDriver::TURBOPUFFER) {
            await $this->call(
                'POST',
                $this->root,
                dict['deletes' => vec[$id]],
                true,
            );
            return;
        }
        await $this->deletePath($this->root.'/documents/'.\rawurlencode($id));
    }
    public async function search(
        string $terms,
        int $limit,
        dict<string, mixed> $options = dict[],
        \Laravel\Search\SearchConstraints $constraints = shape(),
    ): Awaitable<vec<string>> {
        return Vec\take(
            self::ids(await $this->raw($terms, $limit, $options, $constraints)),
            $limit,
        );
    }

    private static function results(
        dict<arraykey, mixed> $reply,
    ): dict<arraykey, mixed> {
        if (isset($reply['results'])) {
            $results = $reply['results'] as vec<_>;
            return ($results[0] ?? dict[]) as dict<_, _>;
        }
        return $reply;
    }

    private static function ids(dict<arraykey, mixed> $reply): vec<string> {
        $result = self::results($reply);
        $ids = vec[];
        $hits = ($result['hits'] ?? $result['rows'] ?? vec[]) as vec<_>;
        foreach ($hits as $hit) {
            $entry = $hit as dict<_, _>;
            $doc = ($entry['document'] ?? $entry) as dict<_, _>;
            $ids[] = (string)(($doc['id'] ?? null) as arraykey);
        }
        return $ids;
    }

    public async function simplePaginate<T>(
        string $terms,
        int $page,
        int $perPage,
        \Laravel\Search\SearchHydrator<T> $load,
        dict<string, mixed> $options = dict[],
        \Laravel\Search\SearchConstraints $constraints = shape(),
    ): Awaitable<shape('data' => vec<T>, 'has_more' => bool)> {
        invariant($perPage < 250, 'Search pages can contain up to 249 entries');
        $offset = \Hacklar\Pagination::offset($page, $perPage);
        $paging = keyset[
            'page',
            'per_page',
            'hitsPerPage',
            'offset',
            'limit',
            'top_k',
        ];
        $options =
            Dict\filter_keys($options, $name ==> !C\contains($paging, $name));
        $reply = await $this->fetch(
            $terms,
            $perPage + 1,
            $options,
            $constraints,
            $offset,
        );
        $ids = self::ids($reply);
        return shape(
            'data' => await \Laravel\Search\SearchResults::hydrate(
                Vec\take($ids, $perPage),
                $load,
            ),
            'has_more' => C\count($ids) > $perPage,
        );
    }

    // Keep response metadata such as facets and match counts for callers using
    // a backend's native query options.
    public async function raw(
        string $terms,
        int $limit,
        dict<string, mixed> $options = dict[],
        \Laravel\Search\SearchConstraints $constraints = shape(),
    ): Awaitable<dict<arraykey, mixed>> {
        return await $this->fetch($terms, $limit, $options, $constraints, null);
    }

    private async function fetch(
        string $terms,
        int $limit,
        dict<string, mixed> $options,
        \Laravel\Search\SearchConstraints $constraints,
        ?int $offset,
    ): Awaitable<dict<arraykey, mixed>> {
        invariant(
            $limit > 0 && $limit <= 250,
            'Expected search limit between 1 and 250',
        );
        $ranking = \Laravel\Search\SearchRanking::assert(
            ($options['ranking'] ?? $this->ranking) as string,
        );
        $textWeight = (float)(($options['text_weight'] ?? 1) as num);
        $semanticWeight = (float)(($options['semantic_weight'] ?? 1) as num);
        $similarity = $options['min_similarity'] ?? null;
        unset($options['ranking']);
        unset($options['text_weight']);
        unset($options['semantic_weight']);
        unset($options['min_similarity']);
        $mix = null;
        if ($ranking === \Laravel\Search\SearchRanking::HYBRID) {
            invariant(
                \is_finite($textWeight) &&
                    \is_finite($semanticWeight) &&
                    $textWeight >= 0 &&
                    $semanticWeight >= 0 &&
                    ($textWeight > 0 || $semanticWeight > 0),
                'Invalid hybrid search weights',
            );
            if ($textWeight === 0.0)
                $ranking = \Laravel\Search\SearchRanking::SEMANTIC;
            else if ($semanticWeight === 0.0)
                $ranking = \Laravel\Search\SearchRanking::TEXT;
            else {
                $scale = \HH\Lib\Math\maxva($textWeight, $semanticWeight);
                $mix = ($semanticWeight / $scale) /
                    ($textWeight / $scale + $semanticWeight / $scale);
            }
        }
        $compiled = $this->schema
            ->options($this->driver, $terms, $ranking, $constraints);
        if ($compiled is null) return dict[];
        $options = Dict\merge($options, $compiled);
        $vector = null;
        if ($ranking !== \Laravel\Search\SearchRanking::TEXT) {
            if (Str\trim($terms) === '') return dict[];
            $vectors = $this->vectors;
            invariant(
                $vectors is nonnull,
                'Search engine has no configured embedder',
            );
            $vector = await $vectors->query($terms);
            if ($similarity is nonnull) {
                invariant(
                    $similarity is num &&
                        $similarity >=
                            (
                                $this->driver ===
                                    \Laravel\Search\SearchDriver::MEILI
                                    ? 0
                                    : -1
                            ) &&
                        $similarity <= 1,
                    'Invalid minimum search similarity',
                );
                invariant(
                    $this->driver !== \Laravel\Search\SearchDriver::TURBOPUFFER,
                    'Turbopuffer does not support a similarity cutoff',
                );
            }
        }
        switch ($this->driver) {
            case \Laravel\Search\SearchDriver::MEILI:
                $args = dict[
                    'q' => $terms,
                    'limit' => $limit,
                    'attributesToRetrieve' => vec['id'],
                ];
                if ($offset is nonnull) $args['offset'] = $offset;
                if ($ranking !== \Laravel\Search\SearchRanking::TEXT) {
                    $vectors = $this->vectors as nonnull;
                    $args['hybrid'] = dict[
                        'embedder' => $vectors->meiliName(),
                        'semanticRatio' => $mix ?? 1.0,
                    ];
                    if ($vector is nonnull) $args['vector'] = $vector;
                    if ($similarity is nonnull)
                        $args['rankingScoreThreshold'] = $similarity;
                }
                return await $this->call(
                    'POST',
                    $this->root.'/search',
                    Dict\merge($args, $options),
                    true,
                );
            case \Laravel\Search\SearchDriver::TYPESENSE:
                return await $this->typesenseSearch(
                    $terms,
                    $limit,
                    $ranking,
                    $vector,
                    $mix,
                    $similarity as ?num,
                    $options,
                    $offset,
                );
            case \Laravel\Search\SearchDriver::TURBOPUFFER:
                return await $this->pufferSearch(
                    $terms,
                    $limit,
                    $ranking,
                    $vector,
                    $textWeight,
                    $semanticWeight,
                    $options,
                    $offset,
                );
        }
    }

    private async function typesenseSearch(
        string $terms,
        int $limit,
        \Laravel\Search\SearchRanking $ranking,
        ?vec<float> $vector,
        ?float $mix,
        ?num $similarity,
        dict<string, mixed> $options,
        ?int $offset,
    ): Awaitable<dict<arraykey, mixed>> {
        $args = Dict\merge(
            dict[
                'q' => $terms === '' ? '*' : $terms,
                'query_by' => Str\join($this->fields, ','),
                'per_page' => (string)$limit,
                'include_fields' => 'id',
            ],
            Dict\map($options, self::typesenseParameter<>),
        );
        if ($offset is nonnull) {
            unset($args['per_page']);
            $args['offset'] = (string)$offset;
            $args['limit'] = (string)$limit;
        }
        if ($ranking === \Laravel\Search\SearchRanking::TEXT) {
            $pairs = vec[];
            foreach ($args as $key => $value)
                $pairs[] = \rawurlencode($key).'='.\rawurlencode($value);
            return await $this->call(
                'GET',
                $this->root.'/documents/search?'.Str\join($pairs, '&'),
                null,
                true,
            );
        }

        $field = \Laravel\Search\RemoteSearchVectors::FIELD;
        if ($vector is null) {
            if ($ranking === \Laravel\Search\SearchRanking::SEMANTIC) {
                $args['query_by'] = $field;
                $args['prefix'] = 'false';
                unset($args['query_by_weights']);
            } else {
                $prefix = $args['prefix'] ?? 'true';
                $fields = $args['query_by'] ?? Str\join($this->fields, ',');
                $names = Str\split($fields, ',');
                $args['prefix'] = (
                    Str\contains($prefix, ',')
                        ? $prefix
                        : Str\join(Vec\map($names, $_ ==> $prefix), ',')
                ).
                    ',false';
                $args['query_by'] = $fields.','.$field;
                if (isset($args['query_by_weights']))
                    $args['query_by_weights'] .= ',0';
            }
        } else if ($ranking === \Laravel\Search\SearchRanking::SEMANTIC) {
            $args['q'] = '*';
        }
        $query =
            $field.':('.(\json_encode($vector ?? vec[]) as string).', k: 1000';
        if ($mix is nonnull) $query .= ', alpha: '.(string)$mix;
        if ($similarity is nonnull)
            $query .=
                ', distance_threshold: '.(string)(1.0 - (float)$similarity);
        $args['vector_query'] = $query.')';
        $args['collection'] = $this->index;
        $reply = await $this->call(
            'POST',
            '/multi_search',
            dict['searches' => vec[$args]],
            true,
        );
        $results = ($reply['results'] ?? vec[]) as vec<_>;
        $result = ($results[0] ?? dict[]) as dict<_, _>;
        if (($result['code'] ?? null) === 404) return dict[];
        invariant(!isset($result['error']), 'Typesense vector search failed');
        return $reply;
    }

    private static function typesenseParameter(mixed $value): string {
        if ($value is string) return $value;
        if ($value is vec<_> && C\every($value, $item ==> $item is string))
            return Str\join(Vec\map($value, $item ==> $item as string), ',');
        return \json_encode($value) as string;
    }

    private async function pufferSearch(
        string $terms,
        int $limit,
        \Laravel\Search\SearchRanking $ranking,
        ?vec<float> $vector,
        float $textWeight,
        float $semanticWeight,
        dict<string, mixed> $options,
        ?int $offset,
    ): Awaitable<dict<arraykey, mixed>> {
        $scores =
            Vec\map($this->fields, $field ==> vec[$field, 'BM25', $terms]);
        $text = $terms === '' ? vec['id', 'asc'] : vec['Sum', $scores];
        $args = Dict\merge(dict['top_k' => $limit], $options);
        if (
            $offset is nonnull &&
            $ranking !== \Laravel\Search\SearchRanking::HYBRID
        )
            $args['offset'] = $offset;
        if ($ranking === \Laravel\Search\SearchRanking::TEXT) {
            return await $this->call(
                'POST',
                $this->root.'/query',
                Dict\merge(dict['rank_by' => $text], $args),
                true,
            );
        }
        $semantic = $vector is null
            ? vec[
                \Laravel\Search\RemoteSearchVectors::INPUT,
                'ANN',
                vec['Embed', $terms],
            ]
            : vec[\Laravel\Search\RemoteSearchVectors::FIELD, 'ANN', $vector];
        if ($ranking === \Laravel\Search\SearchRanking::SEMANTIC) {
            return await $this->call(
                'POST',
                $this->root.'/query',
                Dict\merge(dict['rank_by' => $semantic], $args),
                true,
            );
        }
        $window = $limit;
        if ($offset is nonnull) {
            invariant(
                $offset <= 10000 - $limit,
                'Turbopuffer search window exceeds 10000',
            );
            $window += $offset;
            // All pages use the same candidate pool so reciprocal ranks stay stable.
            $args['top_k'] = 10000;
        }
        $reply = await $this->call(
            'POST',
            $this->root.'/query',
            dict[
                'queries' => vec[
                    Dict\merge(dict['rank_by' => $text], $args),
                    Dict\merge(dict['rank_by' => $semantic], $args),
                ],
                'limit' => $window,
                'rerank_by' => vec[
                    'RRF',
                    dict['weights' => vec[$textWeight, $semanticWeight]],
                ],
            ],
            true,
        );
        if ($offset is null || C\is_empty($reply)) return $reply;
        // Slice the fused list. Applying offsets before fusion would change ranks.
        $result = self::results($reply);
        $result['rows'] =
            Vec\slice(($result['rows'] ?? vec[]) as vec<_>, $offset);
        return $result;
    }
}
