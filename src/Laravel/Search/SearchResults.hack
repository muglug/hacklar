namespace Laravel\Search;

use namespace HH\Lib\{C, Dict, Vec};
type SearchHydrator<T> = (function(vec<string>): Awaitable<dict<string, T>>);

final class SearchResults {
    public static async function hydrate<T>(
        vec<string> $ids,
        \Laravel\Search\SearchHydrator<T> $load,
    ): Awaitable<vec<T>> {
        if (C\is_empty($ids)) return vec[];
        $unique = Vec\unique($ids);
        return vec(Dict\select_keys(await $load($unique), $unique));
    }
}
