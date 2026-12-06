namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Dict, Vec};
use namespace Lara;

trait HasRelationships<TModel> {
    private dict<string, shape(
        'relation' => Lara\NamedRelation<TModel>,
        'value' => mixed,
    )> $relations = dict[];

    abstract protected function modelForRelations(): TModel;
    abstract public function getConnection(): Lara\Executor;

    public function getRelations(): dict<string, mixed> {
        return Dict\map($this->relations, $entry ==> $entry['value']);
    }

    public function getRelation<TValue>(
        Lara\RelationLabel<TModel, TValue> $relation,
    ): TValue {
        return $relation->read($this->relations[$relation->name()]['value']);
    }

    public function relationLoaded(Lara\NamedRelation<TModel> $relation): bool {
        return C\contains_key($this->relations, $relation->name());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent model API. */
    public function setRelation<TValue>(
        Lara\RelationLabel<TModel, TValue> $relation,
        TValue $value,
    ): this {
        $this->relations[$relation->name()] =
            shape('relation' => $relation, 'value' => $value);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent model API. */
    public function unsetRelation(Lara\NamedRelation<TModel> $relation): this {
        unset($this->relations[$relation->name()]);
        return $this;
    }

    public function unsetRelations(): this {
        $this->relations = dict[];
        return $this;
    }

    public function withoutRelations(): this {
        $copy = clone $this;
        return $copy->unsetRelations();
    }

    public async function getRelationValue<TValue>(
        Lara\RelationLabel<TModel, TValue> $relation,
    ): Awaitable<TValue> {
        if ($this->relationLoaded($relation))
            return $this->getRelation($relation);

        $value = await $relation->loadLazily($this->modelForRelations());
        if ($this->relationLoaded($relation))
            return $this->getRelation($relation);

        $this->setRelation($relation, $value);
        return $value;
    }

    public async function load(
        Lara\NamedRelation<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations($relations, false);
        return $this;
    }

    public async function loadMissing(
        Lara\NamedRelation<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations($relations, true);
        return $this;
    }

    protected async function reloadRelations(): Awaitable<void> {
        await $this->loadRelations(
            Vec\map($this->relations, $entry ==> $entry['relation']),
            false,
        );
    }

    private async function loadRelations(
        vec<Lara\NamedRelation<TModel>> $relations,
        bool $missing,
    ): Awaitable<void> {
        $models = vec[$this->modelForRelations()];
        $byName = Dict\from_values($relations, $relation ==> $relation->name());
        foreach ($byName as $relation) {
            await $relation->loadEagerly(
                $this->getConnection(),
                $models,
                $missing ? $_ ==> !$this->relationLoaded($relation) : null,
            );
        }
    }
}
