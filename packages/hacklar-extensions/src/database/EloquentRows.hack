namespace Hacklar;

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
}
