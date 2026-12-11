namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Vec;
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\Sql;

/**
 * Laravel's MorphTo extends BelongsTo and, once the morph type is known,
 * swaps in the target model's query. Hack types a relation's query
 * statically, so this relation carries the declaring model's query, as
 * Laravel's eager MorphTo (morphEagerTo) does, and reaches each target type
 * through typed lookups that bin/models generates. The differences:
 *
 * - addConstraints limits the declaring model's query to no rows, so the
 *   query methods forwarded from Relation never read or write unrelated
 *   child rows. Results come from getResults() and getEager().
 * - constrain(), morphWith() and morphWithCount() take generated shapes
 *   keyed by morph alias. morphWith's per-type eager-load arrays become
 *   per-type callbacks that call with(), since relation labels belong to
 *   one model.
 * - Laravel buffers select and withoutGlobalScopes calls and replays them
 *   on each target query. Column labels belong to one model, so only the
 *   soft-delete calls are buffered; replayMacros applies them to targets
 *   whose generated query implements SoftDeletingQuery.
 * - is() compares the morph type and key of a target, which is typed as
 *   the generated target union.
 */
final class MorphTo<
    TFields,
    TModel,
    TRelations,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as arraykey,
    TTarget,
    TConstraints,
    TCounts,
>
    extends Relation<TFields, TModel, TRelations, TModel, TQuery, ?TTarget>
    implements \HackCompat\Database\MorphToRelation<TTarget> {
    use Concerns\InteractsWithDictionary;

    private vec<TModel> $models = vec[];
    private dict<arraykey, dict<arraykey, vec<TModel>>> $dictionary = dict[];
    private vec<\HackCompat\Database\MorphToMacro> $macroBuffer = vec[];
    private vec<TConstraints> $morphableConstraints = vec[];
    private vec<TConstraints> $morphableEagerLoads = vec[];
    private vec<TCounts> $morphableEagerLoadCounts = vec[];

    public function __construct(
        TQuery $query,
        TModel $parent,
        private string $foreignKey,
        private dict<string, string> $ownerKeys,
        private string $morphType,
        private string $relationName,
        private (function(TModel): (?string, ?TKey)) $referenceOf,
        private (function(?TTarget): (?string, ?TKey)) $keysOf,
        private (function(
            MorphTo<
                TFields,
                TModel,
                TRelations,
                TQuery,
                TKey,
                TTarget,
                TConstraints,
                TCounts,
            >,
            string,
            TKey,
        ): Awaitable<?TTarget>) $find,
        private (function(
            MorphTo<
                TFields,
                TModel,
                TRelations,
                TQuery,
                TKey,
                TTarget,
                TConstraints,
                TCounts,
            >,
            vec<TModel>,
        ): Awaitable<vec<?TTarget>>) $load,
        private (function(TModel, ?TTarget): void) $setRelation,
        private (function(
            string,
        ): \HackCompat\Database\EloquentModel) $createModel,
        private ?(function(TTarget): void) $assign = null,
        private ?(function(): void) $clear = null,
    ) {
        parent::__construct($query, $parent);
        $this->addConstraints();
    }

    public function addConstraints(): void {
        $this->query->whereRaw(Sql::raw('0 = 1'));
    }

    public function addEagerConstraints(vec<TModel> $models): void {
        $this->models = $models;
        $this->buildDictionary($models);
    }

    // Group the models by morph type and foreign key.
    protected function buildDictionary(vec<TModel> $models): void {
        foreach ($models as $model) {
            list($type, $key) = ($this->referenceOf)($model);
            if ($type is null || $type === '' || $key is null) continue;
            $typeKey = $this->getDictionaryKey($type);
            $foreignKey = $this->getDictionaryKey($key);
            $this->dictionary[$typeKey] ??= dict[];
            $this->dictionary[$typeKey][$foreignKey] ??= vec[];
            $this->dictionary[$typeKey][$foreignKey][] = $model;
        }
    }

    // Load each type's targets and set them on the eager models.
    <<__Override>>
    public async function getEager(): Awaitable<vec<TModel>> {
        $models = $this->models;
        $targets = await ($this->load)($this, $models);
        foreach ($models as $index => $model)
            ($this->setRelation)($model, $targets[$index] ?? null);
        return $models;
    }

    public function initRelation(
        vec<TModel> $models,
        string $relation,
    ): vec<TModel> {
        foreach ($models as $model)
            ($this->setRelation)($model, null);
        return $models;
    }

    // getEager() matches the targets to their models, as in Laravel.
    public function match(
        vec<TModel> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TModel> {
        return $models;
    }

    // The declaring model's foreign key; existence checks go through the
    // generated per-type relation labels.
    public function getExistenceCompareKey(): string {
        return $this->getQualifiedForeignKeyName();
    }

    public function createModelByType(
        string $type,
    ): \HackCompat\Database\EloquentModel {
        return ($this->createModel)($type);
    }

    public async function getResults(): Awaitable<?TTarget> {
        list($type, $key) = ($this->referenceOf)($this->parent);
        if ($type is null && $key is null) return null;
        invariant(
            $type is nonnull && $key is nonnull,
            'Incomplete polymorphic key',
        );
        return await ($this->find)($this, $type, $key);
    }

    public function getChild(): TModel {
        return $this->parent;
    }

    public function getRelationName(): string {
        return $this->relationName;
    }

    public function getMorphType(): string {
        return $this->morphType;
    }

    public function getForeignKeyName(): string {
        return $this->foreignKey;
    }

    public function getQualifiedForeignKeyName(): string {
        $child = $this->parent;
        invariant(
            $child is Model<_, _, _, _, _>,
            'Expected a child Eloquent model',
        );
        return $child->getTable().'.'.$this->foreignKey;
    }

    // The current type's owner key, as Laravel's lazy MorphTo resolves it.
    public function getOwnerKeyName(): ?string {
        list($type, $_key) = ($this->referenceOf)($this->parent);
        return $type is null ? null : $this->ownerKey($type);
    }

    // Laravel returns an empty string while the type is unknown.
    public function getQualifiedOwnerKeyName(): string {
        list($type, $_key) = ($this->referenceOf)($this->parent);
        if ($type is null) return '';
        return $this->createModelByType($type)->getTable().
            '.'.
            $this->ownerKey($type);
    }

    public function getParentKey(): ?TKey {
        list($_type, $key) = ($this->referenceOf)($this->parent);
        return $key;
    }

    // The owner key of a morph type's model.
    public function getMorphOwnerKey(string $type): string {
        return $this->ownerKey($type);
    }

    /**
     * The types for the whereHasMorph() family, each with a new query of
     * its model; Laravel's "*" reads the stored types, here every type the
     * relation declares, or the named ones.
     */
    public function morphTypeQueries(
        ?vec<string> $types = null,
    ): vec<\HackCompat\Database\MorphTypeQuery> {
        $queries = vec[];
        foreach ($types ?? Vec\keys($this->ownerKeys) as $type) {
            $model = $this->createModelByType($type);
            invariant(
                $model is Model<_, _, _, _, _>,
                'Expected an Eloquent model',
            );
            $queries[] = \HackCompat\Database\MorphTypeQuery::of(
                $type,
                $model->newQuery(),
            );
        }
        return $queries;
    }

    private function ownerKey(string $type): string {
        $key = $this->ownerKeys[$type] ?? null;
        invariant($key is nonnull, 'Unknown morph type %s', $type);
        return $key;
    }

    // Laravel's gatherKeysByType: the foreign keys of the eager models of
    // one morph type, as non-empty strings when the key type is 'string'.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function gatherKeysByType(
        string $type,
        string $keyType,
    ): vec<arraykey> {
        $keys = Vec\keys(
            $this->dictionary[$this->getDictionaryKey($type)] ?? dict[],
        );
        if ($keyType !== 'string') return $keys;
        return Vec\map(
            Vec\filter(
                $keys,
                $key ==> $key !== 0 && $key !== '' && $key !== '0',
            ),
            $key ==> (string)$key,
        );
    }

    // Laravel's getEagerModelKeys: the distinct foreign keys of the models,
    // sorted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getEagerModelKeys(vec<TModel> $models): vec<TKey> {
        $keys = vec[];
        foreach ($models as $model) {
            $key = $this->getForeignKeyFrom($model);
            if ($key is nonnull) $keys[] = $key;
        }
        return Vec\sort(Vec\unique($keys));
    }

    // Laravel's getResultsByType: the targets of the eager models of one
    // morph type, through the generated per-type lookup.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected async function getResultsByType(
        string $type,
    ): Awaitable<vec<TTarget>> {
        $models = vec[];
        foreach (
            $this->dictionary[$this->getDictionaryKey($type)] ?? dict[] as
                $group
        )
            foreach ($group as $model)
                $models[] = $model;
        $targets = vec[];
        foreach (await ($this->load)($this, $models) as $target)
            if ($target is nonnull) $targets[] = $target;
        return $targets;
    }

    // The model's foreign key value.
    protected function getForeignKeyFrom(TModel $model): ?TKey {
        list($_type, $key) = ($this->referenceOf)($model);
        return $key;
    }

    // The target's owner key value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getRelatedKeyFrom(?TTarget $model): ?TKey {
        list($_type, $key) = ($this->keysOf)($model);
        return $key;
    }

    // Laravel's compareKeys: empty keys never match; integer keys compare
    // as integers.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function compareKeys(mixed $parentKey, mixed $relatedKey): bool {
        if (
            $parentKey is null ||
            $relatedKey is null ||
            $parentKey === '' ||
            $relatedKey === '' ||
            $parentKey === 0 ||
            $relatedKey === 0
        )
            return false;
        if ($parentKey is int || $relatedKey is int) {
            return \HH\Lib\Str\to_int((string)$parentKey) ===
                \HH\Lib\Str\to_int((string)$relatedKey);
        }
        return $parentKey === $relatedKey;
    }

    public function getDictionary(
    ): dict<arraykey, dict<arraykey, vec<TModel>>> {
        return $this->dictionary;
    }

    // Per-type callbacks for the target queries. Later calls take
    // precedence for a type, as Laravel's array_merge does.
    public function constrain(TConstraints $callbacks): this {
        $this->morphableConstraints[] = $callbacks;
        return $this;
    }

    // Per-type callbacks that eager load the targets' relations.
    public function morphWith(TConstraints $with): this {
        $this->morphableEagerLoads[] = $with;
        return $this;
    }

    // Per-type relation aggregates for the targets.
    public function morphWithCount(TCounts $withCount): this {
        $this->morphableEagerLoadCounts[] = $withCount;
        return $this;
    }

    // The callbacks the generated lookups apply, newest first.
    public function getMorphableConstraints(): vec<TConstraints> {
        return Vec\reverse($this->morphableConstraints);
    }

    public function getMorphableEagerLoads(): vec<TConstraints> {
        return Vec\reverse($this->morphableEagerLoads);
    }

    public function getMorphableEagerLoadCounts(): vec<TCounts> {
        return Vec\reverse($this->morphableEagerLoadCounts);
    }

    public function withTrashed(): this {
        $this->macroBuffer[] = \HackCompat\Database\MorphToMacro::WITH_TRASHED;
        return $this;
    }

    public function withoutTrashed(): this {
        $this->macroBuffer[] =
            \HackCompat\Database\MorphToMacro::WITHOUT_TRASHED;
        return $this;
    }

    public function onlyTrashed(): this {
        $this->macroBuffer[] = \HackCompat\Database\MorphToMacro::ONLY_TRASHED;
        return $this;
    }

    // Apply the buffered soft-delete calls to a target's query; targets
    // without soft deletes ignore them, as Laravel's hasMacro check does.
    public function replayMacros<TQ>(TQ $query): TQ {
        if (!($query is \HackCompat\Database\SoftDeletingQuery)) return $query;
        foreach ($this->macroBuffer as $macro) {
            switch ($macro) {
                case \HackCompat\Database\MorphToMacro::WITH_TRASHED:
                    $query->withTrashed();
                    break;
                case \HackCompat\Database\MorphToMacro::WITHOUT_TRASHED:
                    $query->withoutTrashed();
                    break;
                case \HackCompat\Database\MorphToMacro::ONLY_TRASHED:
                    $query->onlyTrashed();
                    break;
            }
        }
        return $query;
    }

    // Touch the target's timestamps when the relation has one.
    <<__Override>>
    public async function touch(): Awaitable<void> {
        if ($this->getParentKey() is null) return;
        $target = await $this->getResults();
        if (!($target is \Hacklar\MorphTarget)) return;
        $model = $target->relatedModel();
        invariant(
            $model is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        if (!$model::isIgnoringTouch(\get_class($model))) await $model->touch();
    }

    // The morph type and key that point at the target, for whereMorphedTo.
    public function morphKeysFor(?TTarget $model): (?string, ?TKey) {
        return ($this->keysOf)($model);
    }

    public function is(?TTarget $model): bool {
        if ($model is null) return false;
        list($type, $key) = ($this->keysOf)($model);
        list($currentType, $currentKey) = ($this->referenceOf)($this->parent);
        if ($type is null || $type !== $currentType) return false;
        // As Laravel's compareKeys(): empty keys never match.
        if (!$this->compareKeys($currentKey, $key)) return false;
        // As Laravel compares the related model's connection, which is the
        // parent's unless the target names another.
        if ($model is \Hacklar\MorphTarget) {
            $related = $model->relatedModel();
            $parent = $this->parent;
            if (
                $related
                    is \Illuminate\Database\Eloquent\Model<_, _, _, _, _> &&
                $parent is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>
            )
                return $related->getConnectionName() ===
                    $parent->getConnectionName();
        }
        return true;
    }

    public function isNot(?TTarget $model): bool {
        return !$this->is($model);
    }

    public function associate(TTarget $model): TModel {
        $assign = $this->assign;
        if ($assign is null)
            throw new \LogicException('This polymorphic relation is read-only');
        $assign($model);
        return $this->parent;
    }

    public function dissociate(): TModel {
        $clear = $this->clear;
        if ($clear is null)
            throw new \LogicException(
                'This polymorphic relation cannot be cleared',
            );
        $clear();
        return $this->parent;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's alias returns the child like dissociate. */
    public function disassociate(): TModel {
        return $this->dissociate();
    }
}
