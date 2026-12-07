namespace Laravel\Search;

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
