namespace Hacklar;

use type HackCompat\{Page};

use namespace HH\Lib\Vec;
use type Illuminate\Database\Eloquent\Builder;

final class EloquentRows {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Legacy row reads. */
    public static async function get<TFields, TModel, TRow>(
        Builder<TFields, TModel> $query,
        (function(TModel): TRow) $toRow,
    ): Awaitable<vec<TRow>> {
        return Vec\map(await $query->get(), $toRow);
    }

    public static async function first<TFields, TModel, TRow>(
        Builder<TFields, TModel> $query,
        (function(TModel): TRow) $toRow,
    ): Awaitable<?TRow> {
        $model = await $query->first();
        return $model is null ? null : $toRow($model);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Legacy page row reads. */
    public static async function paginate<TFields, TModel, TRow>(
        Builder<TFields, TModel> $query,
        (function(TModel): TRow) $toRow,
        int $page,
        int $perPage,
    ): Awaitable<Page<TRow>> {
        $result = await $query->paginate($perPage, 'page', $page);
        return shape(
            'data' => Vec\map($result->items(), $toRow),
            'page' => $result->currentPage(),
            'per_page' => $result->perPage(),
            'total' => $result->total(),
            'last_page' => $result->lastPage(),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Legacy simple page row reads. */
    public static async function simplePaginate<TFields, TModel, TRow>(
        Builder<TFields, TModel> $query,
        (function(TModel): TRow) $toRow,
        int $page,
        int $perPage,
    ): Awaitable<shape('data' => vec<TRow>, 'has_more' => bool)> {
        $result = await $query->simplePaginate($perPage, 'page', $page);
        return shape(
            'data' => Vec\map($result->items(), $toRow),
            'has_more' => $result->hasMorePages(),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Legacy cursor page row reads. */
    public static async function cursorPaginate<TFields, TModel, TRow>(
        Builder<TFields, TModel> $query,
        (function(TModel): TRow) $toRow,
        int $size,
        ?string $cursor = null,
    ): Awaitable<CursorPage<TRow>> {
        $result = await $query->cursorPaginate($size, 'cursor', $cursor);
        return shape(
            'data' => Vec\map($result->items(), $toRow),
            'next_cursor' => $result->nextCursor()?->encode(),
            'previous_cursor' => $result->previousCursor()?->encode(),
        );
    }
}
