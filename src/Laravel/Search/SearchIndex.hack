namespace Laravel\Search;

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
