namespace Laravel\Search;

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
