namespace Laravel\Search;

use namespace HH\Lib\{C, Dict, Str, Vec};
type SearchText = (function(string, int): Awaitable<vec<string>>);
type EmbedText = (function(string): Awaitable<vec<float>>);

final class HttpEmbedder {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $url,
        private string $model,
        private string $token,
    ) {}
    public async function embed(string $text): Awaitable<vec<float>> {
        $headers = dict['Content-Type' => 'application/json'];
        if ($this->token !== '')
            $headers['Authorization'] = 'Bearer '.$this->token;
        $reply = await $this->http->request(
            'POST',
            $this->url,
            $headers,
            \json_encode(dict['model' => $this->model, 'input' => $text])
                as string,
        );
        invariant(
            $reply['status'] === 200,
            'Embedding service returned HTTP %d',
            $reply['status'],
        );
        $obj = self::object($reply['body']);
        $data = ($obj['data'] ?? null) as vec<_>;
        return \Laravel\Search\VectorSearchIndex::vector(
            (($data[0] as dict<_, _>)['embedding'] ?? null) as vec<_>,
        );
    }
    private static function object(string $body): dict<arraykey, mixed> {
        return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }
}

final class VectorSearchIndex implements \Laravel\Search\SearchIndex {
    private string $indexId;
    public function __construct(
        private \Hacklar\Executor $db,
        string $index,
        private vec<string> $fields,
        private \Laravel\Search\EmbedText $embed,
        private ?\Laravel\Search\SearchText $textSearch = null,
    ) {
        $this->indexId = \hash('sha256', $index) as string;
    }
    public async function configure(): Awaitable<void> {}
    public async function flush(): Awaitable<void> {
        await $this->db->execute(
            \Hacklar\Sql::raw(
                'DELETE FROM lara_search_vectors WHERE index_id = ',
            )
                ->then(\Hacklar\Sql::value($this->indexId)),
        );
    }
    public async function deleteIndex(): Awaitable<void> {
        await $this->flush();
    }
    public static function vector(vec<mixed> $values): vec<float> {
        $out = vec[];
        foreach ($values as $v) {
            invariant($v is num && \is_finite((float)$v), 'Invalid embedding');
            $out[] = (float)$v;
        }
        return $out;
    }
    private static function normalized(vec<float> $values): vec<float> {
        $norm = 0.0;
        foreach ($values as $v)
            $norm += $v * $v;
        invariant(
            $norm > 0.0 && \is_finite($norm),
            'Expected a finite nonzero embedding',
        );
        $scale = \HH\Lib\Math\sqrt($norm);
        return Vec\map($values, $v ==> $v / $scale);
    }
    public async function put(
        string $id,
        dict<string, string> $fields,
    ): Awaitable<void> {
        $parts = vec[];
        foreach ($this->fields as $key) {
            $term = Str\trim($fields[$key] ?? '');
            if ($term !== '') $parts[] = $term;
        }
        if (C\is_empty($parts)) {
            await $this->remove($id);
            return;
        }
        $v = self::normalized(await ($this->embed)(Str\join($parts, "\n\n")));
        $json = \json_encode($v) as string;
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_search_vectors',
            vec[dict[
                'index_id' => $this->indexId,
                'record_id' => $id,
                'embedding' => $json,
            ]],
            dict['embedding' => $json],
        );
    }
    public async function remove(string $id): Awaitable<void> {
        await $this->db->execute(
            \Hacklar\Sql::raw(
                'DELETE FROM lara_search_vectors WHERE index_id = ',
            )
                ->then(\Hacklar\Sql::value($this->indexId))
                ->then(\Hacklar\Sql::raw(' AND record_id = '))
                ->then(\Hacklar\Sql::value($id)),
        );
    }
    public async function search(
        string $terms,
        int $limit,
        dict<string, mixed> $options = dict[],
    ): Awaitable<vec<string>> {
        invariant($limit > 0 && $limit <= 250, 'Invalid vector search limit');
        if (Str\trim($terms) === '') return vec[];
        $text = $this->textSearch;
        if ($text is null)
            return await $this->nearest($terms, $limit, $options);
        $textWeight = (float)(($options['text_weight'] ?? 1) as num);
        $semanticWeight = (float)(($options['semantic_weight'] ?? 1) as num);
        invariant(
            \is_finite($textWeight) &&
                \is_finite($semanticWeight) &&
                $textWeight >= 0 &&
                $semanticWeight >= 0 &&
                ($textWeight > 0 || $semanticWeight > 0),
            'Invalid hybrid search weights',
        );
        if ($semanticWeight === 0.0)
            return Vec\take(await $text($terms, $limit), $limit);
        if ($textWeight === 0.0)
            return await $this->nearest($terms, $limit, $options);
        $window = \HH\Lib\Math\minva(250, $limit * 3);
        concurrent {
            $lexical = await $text($terms, $window);
            $semantic = await $this->nearest($terms, $window, $options);
        }
        $scores = dict[];
        foreach (
            vec[
                tuple($lexical, $textWeight),
                tuple($semantic, $semanticWeight),
            ] as list($ids, $weight)
        )
            foreach ($ids as $rank => $id)
                $scores[$id] = ($scores[$id] ?? 0.0) + $weight / (61 + $rank);
        return Vec\take(
            Vec\keys(Dict\sort($scores, ($a, $b) ==> $b <=> $a)),
            $limit,
        );
    }
    private async function nearest(
        string $terms,
        int $limit,
        dict<string, mixed> $options,
    ): Awaitable<vec<string>> {
        $query = self::normalized(await ($this->embed)($terms));
        $minimum = ($options['min_similarity'] ?? -1.0) as num;
        invariant(
            $minimum >= -1.0 && $minimum <= 1.0,
            'Invalid minimum cosine similarity',
        );
        $cursor = null;
        $best = dict[];
        do {
            $sql = \Hacklar\Sql::raw(
                'SELECT record_id,embedding FROM lara_search_vectors WHERE index_id = ',
            )->then(\Hacklar\Sql::value($this->indexId));
            if ($cursor is nonnull)
                $sql = $sql->then(\Hacklar\Sql::raw(' AND record_id > '))
                    ->then(\Hacklar\Sql::value($cursor));
            $rows = (
                await $this->db
                    ->execute(
                        $sql->then(
                            \Hacklar\Sql::raw(' ORDER BY record_id LIMIT 250'),
                        ),
                    )
            )['rows'];
            foreach ($rows as $row) {
                $cursor = ($row['record_id'] ?? null) as string;
                $vector = self::read(($row['embedding'] ?? null) as string);
                invariant(
                    C\count($query) === C\count($vector),
                    'Embedding dimensions changed; rebuild the index',
                );
                $score = 0.0;
                foreach ($query as $i => $v)
                    $score += $v * $vector[$i];
                if ($score >= $minimum) $best[$cursor] = $score;
            }
            // Keep the best page-sized set between database reads.
            $best = Dict\take(Dict\sort($best, ($a, $b) ==> $b <=> $a), $limit);
        } while (C\count($rows) === 250);
        return Vec\keys($best);
    }
    private static function read(string $json): vec<float> {
        return self::vector(
            \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS) as vec<_>,
        );
    }
}
