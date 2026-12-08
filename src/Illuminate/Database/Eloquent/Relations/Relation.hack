namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Dict;
use type Illuminate\Database\Eloquent\{Builder, Model, ModelNotFoundException};
use type Hacklar\Sql;

abstract class Relation<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TResult,
> {
    use \HackCompat\Database\ForwardsRelationQueries<TFields, TModel, TQuery>;
    use \Illuminate\Support\Traits\Conditionable;

    public function __construct(
        protected TQuery $query,
        protected TParent $parent,
    ) {}

    abstract public function getResults(): Awaitable<TResult>;

    public function get(): Awaitable<vec<TModel>> {
        return $this->query->get();
    }

    public function first(): Awaitable<?TModel> {
        return $this->query->first();
    }

    public function firstOrFail(): Awaitable<TModel> {
        return $this->query->firstOrFail();
    }

    public function sole(): Awaitable<TModel> {
        return $this->query->sole();
    }

    /**
     * Laravel forwards find() through __call to the generated query's typed
     * lookup. The relation's query is generic here, so these look models up
     * by a single primary key value on a copy of the relation's query.
     */
    public function find(arraykey $id): Awaitable<?TModel> {
        return $this->query->clone()->whereKey($id)->first();
    }

    public function findMany(vec<arraykey> $ids): Awaitable<vec<TModel>> {
        $query = $this->query->clone();
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $query->whereRaw(Sql::inList($related->getKeyName(), $ids))
            ->get();
    }

    public async function findOrFail(arraykey $id): Awaitable<TModel> {
        $model = await $this->find($id);
        if ($model is nonnull) return $model;
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        throw
            (new ModelNotFoundException())->setModel(\get_class($related), $id);
    }

    public async function findOr(
        arraykey $id,
        (function(): Awaitable<TModel>) $callback,
    ): Awaitable<TModel> {
        $model = await $this->find($id);
        if ($model is nonnull) return $model;
        return await $callback();
    }

    // The model with the key, or a new related model.
    public async function findOrNew(arraykey $id): Awaitable<TModel> {
        return await $this->find($id) ?? $this->newRelatedModel();
    }

    protected function newRelatedModel(): TModel {
        return $this->query->newModelInstance();
    }

    public function getQuery(): TQuery {
        return $this->query;
    }

    public function getParent(): TParent {
        return $this->parent;
    }

    public function getRelated(): TModel {
        return $this->query->getModel();
    }

    public function getModel(): TModel {
        return $this->query->getModel();
    }

    public function getRelatedClass(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return \get_class($related);
    }

    // The parent's qualified primary key.
    public function getQualifiedParentKeyName(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getQualifiedKeyName();
    }

    // The parent model's timestamp columns, as Laravel's createdAt() and
    // updatedAt() return.
    public function createdAt(): ?string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getCreatedAtColumn();
    }

    public function updatedAt(): ?string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getUpdatedAtColumn();
    }

    public function relatedUpdatedAt(): ?string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getUpdatedAtColumn();
    }

    // The relation's query; Eloquent builders extend the base query builder
    // here, so the base query is the same object.
    public function getBaseQuery(): TQuery {
        return $this->query;
    }

    public function getRelationQuery(): TQuery {
        return $this->query;
    }

    // A copy with the global scopes applied, which later changes to the
    // relation's query do not affect.
    public function toBase(): TQuery {
        return $this->query->applyScopes()->clone();
    }

    // Touch the related models' updated_at column through the relation's
    // query unless the related model ignores touches.
    public async function touch(): Awaitable<void> {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        if (!$related::isIgnoringTouch(\get_class($related)))
            await $this->query->touch();
    }

    public function getEager(): Awaitable<vec<TModel>> {
        return $this->get();
    }

    private static int $selfJoinCount = 0;

    // A unique alias for self-relation existence subqueries.
    public static function getRelationCountHash(
        bool $incrementJoinCount = true,
    ): string {
        if ($incrementJoinCount) self::$selfJoinCount++;
        return 'laravel_reserved_'.self::$selfJoinCount;
    }

    private static dict<string, classname<nonnull>> $morphMap = dict[];
    private static bool $requireMorphMap = false;

    // Aliases stored in morph type columns, mapped to model classes.
    // Laravel keys the map by alias, as here.
    public static function morphMap(
        ?dict<string, classname<nonnull>> $map = null,
        bool $merge = true,
    ): dict<string, classname<nonnull>> {
        if ($map is nonnull)
            self::$morphMap = $merge ? Dict\merge(self::$morphMap, $map) : $map;
        return self::$morphMap;
    }

    public static function enforceMorphMap(
        dict<string, classname<nonnull>> $map,
        bool $merge = true,
    ): dict<string, classname<nonnull>> {
        self::requireMorphMap();
        return self::morphMap($map, $merge);
    }

    public static function requireMorphMap(bool $requireMorphMap = true): void {
        self::$requireMorphMap = $requireMorphMap;
    }

    public static function requiresMorphMap(): bool {
        return self::$requireMorphMap;
    }

    public static function getMorphedModel(string $alias): ?classname<nonnull> {
        return self::$morphMap[$alias] ?? null;
    }

    // The alias for a class, or the class name when it has none.
    public static function getMorphAlias(
        classname<nonnull> $className,
    ): string {
        foreach (self::$morphMap as $alias => $class) {
            if ($class === $className) return $alias;
        }
        if (self::$requireMorphMap)
            throw new \Illuminate\Database\ClassMorphViolationException(
                $className,
            );
        return $className;
    }

    public function __clone(): void {
        $this->query = clone $this->query;
    }
}
