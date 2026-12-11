namespace HackCompat\Database;

/**
 * The part of an Eloquent model that does not depend on its generated
 * field, insert and update types. Laravel's Collection, Factory, Prunable
 * and ModelInspector take any Model; Hack cannot constrain a type
 * parameter to Model<_, _, _, _, _>, so they take this interface, which
 * Illuminate\Database\Eloquent\Model implements.
 */
interface EloquentModel extends \JsonSerializable {
    // A new, unsaved instance of the concrete model on the executor.
    <<__NeedsConcrete>>
    public static function newModelOn(\Hacklar\Executor $db): this;
    public function newInstance(
        dict<string, mixed> $attributes = dict[],
        bool $exists = false,
    ): this;
    public function getKey(): mixed;
    public function getKeyName(): string;
    public function getKeyType(): string;
    public function getIncrementing(): bool;
    public function getQualifiedKeyName(): string;
    public function getTable(): string;
    public function getConnectionName(): ?string;
    public function getConnection(): \Hacklar\Executor;
    public function getAttributes()[]: dict<string, \HackCompat\Scalar>;
    public function getAttributeByName(string $key): mixed;
    public function save(): Awaitable<bool>;
    public function delete(): Awaitable<?bool>;
    public function forceDelete(): Awaitable<?bool>;
    public static function isSoftDeletable(): bool;
    public function fresh(): Awaitable<?this>;
    public function refresh(): Awaitable<this>;
    public function is(mixed $model): bool;
    public function toArray(): dict<string, mixed>;
    public function toJson(int $options = 0): string;
    public function setVisible(vec<string> $visible)[write_props]: this;
    public function setHidden(vec<string> $hidden)[write_props]: this;
    public function mergeVisible(vec<string> $visible)[write_props]: this;
    public function mergeHidden(vec<string> $hidden)[write_props]: this;
    public function makeVisible(
        \Illuminate\Database\Eloquent\Concerns\VisibilityAttributes $attributes,
        string ...$more
    )[write_props]: this;
    public function makeHidden(
        \Illuminate\Database\Eloquent\Concerns\VisibilityAttributes $attributes,
        string ...$more
    )[write_props]: this;
    public function setAppends(vec<string> $appends)[write_props]: this;
    public function withoutAppends()[write_props]: this;
    public function mergeAppends(vec<string> $appends)[write_props]: this;
    public function touch(): Awaitable<bool>;
    // What ModelInspector reports.
    public function newQuery(): nonnull;
    public function isFillable(string $key): bool;
    public function getHidden()[]: vec<string>;
    public function getVisible()[]: vec<string>;
    public function hasAppended(string $attribute)[]: bool;
    public function getCasts(): dict<string, string>;
    public function getDates(): vec<?string>;
    public function relationDefinitions(
    ): vec<\Illuminate\Database\Eloquent\ModelRelationInfo>;
    public function getDispatchedEventNames(): vec<string>;
    public function getQueueableRelations(): vec<string>;
    // Relationship autoloading; see Collection::withRelationshipAutoloading.
    public function hasRelationAutoloadCallback(): bool;
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function autoloadRelationsUsing(
        (function(string): Awaitable<void>) $callback,
        ?string $context = null,
    ): this;
    public function loadMissingRelationPaths(
        vec<mixed> $models,
        vec<string> $paths,
    ): Awaitable<void>;
    public function getEventListenerCounts(): dict<string, int>;
    public function toResource(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?class<\Illuminate\Http\Resources\Json\JsonResource> $resourceClass =
            null,
    ): \Illuminate\Http\Resources\Json\JsonResource;
    public static function unguarded<T>((function(): T) $callback): T;
    public static function withoutEvents<T>((function(): T) $callback): T;
}
