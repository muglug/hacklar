namespace Hacklar;

use namespace HH\Lib\C;
use type Illuminate\Database\Eloquent\Model;

final class EagerLoadState {
    private dict<string, keyset<string>> $matched = dict[];

    public function __construct(private bool $missingOnly = false) {}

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
        $name = $relation->name();
        $shouldLoad = $this->missingOnly
            ? (TModel $model) ==> !(
                $model is Model<_, _, _, _> &&
                C\contains_key($model->getRelations(), $name)
            )
            : null;
        await $relation->loadEagerly($db, $pending, $shouldLoad);
        $this->matched[$label] = $matched;
    }
}
