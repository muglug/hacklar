namespace Hacklar;

use namespace HH\Lib\C;
use type Illuminate\Database\Eloquent\Model;

final class EagerLoadState {
    private dict<string, keyset<string>> $matched = dict[];

    public function __construct(private bool $missingOnly = false) {}

    public async function loadSelections<TModel>(
        Executor $db,
        vec<TModel> $models,
        vec<EagerLoad<TModel>> $selections,
    ): Awaitable<void> {
        if (C\is_empty($models)) return;
        // The latest explicit projection wins, and nested loads use its cached models.
        $projections = dict[];
        foreach ($selections as $index => $selection) {
            if (
                $selection is ProjectedEagerLoad &&
                $selection->hasEagerLoadProjection()
            )
                $projections[$selection->name()] = $index;
        }
        $started = keyset[];
        foreach ($selections as $index => $selection) {
            $name = $selection->name();
            $preferred = $projections[$name] ?? null;
            if ($preferred is nonnull) {
                unset($projections[$name]);
                $started[] = $preferred;
                await $selections[$preferred]->eagerLoad($db, $models, $this);
            }
            if (!C\contains($started, $index))
                await $selection->eagerLoad($db, $models, $this);
        }
    }

    public async function load<TModel>(
        Executor $db,
        NamedRelation<TModel> $relation,
        vec<TModel> $models,
    ): Awaitable<void> {
        $label = \spl_object_hash($relation->eagerLoadIdentity()) as string;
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
