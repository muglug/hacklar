namespace Lara;

use namespace HH\Lib\C;

final class EagerLoadState {
    private dict<string, keyset<string>> $matched = dict[];

    public async function load<TModel>(
        Executor $db,
        NamedRelation<TModel> $relation,
        vec<TModel> $models,
    ): Awaitable<void> {
        $label = \spl_object_hash($relation) as string;
        $matched = $this->matched[$label] ?? keyset[];
        $pending = vec[];
        foreach ($models as $model) {
            $id = \spl_object_hash($model) as string;
            if (C\contains($matched, $id)) continue;
            $matched[] = $id;
            $pending[] = $model;
        }
        if (C\is_empty($pending)) return;
        await $relation->loadEagerly($db, $pending);
        $this->matched[$label] = $matched;
    }
}
