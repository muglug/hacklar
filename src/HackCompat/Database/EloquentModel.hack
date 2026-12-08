namespace HackCompat\Database;

/**
 * The part of an Eloquent model that does not depend on its generated
 * field, insert and update types. Laravel's Collection, Factory, Prunable
 * and ModelInspector take any Model; Hack cannot constrain a type
 * parameter to Model<_, _, _, _>, so they take this interface, which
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
    public function getQualifiedKeyName(): string;
    public function getTable(): string;
    public function getConnectionName(): ?string;
    public function getConnection(): \Hacklar\Executor;
    public function getAttributes()[]: dict<string, \HackCompat\Scalar>;
    public function save(): Awaitable<bool>;
    public function delete(): Awaitable<?bool>;
    public function forceDelete(): Awaitable<?bool>;
    public function isSoftDeletable(): bool;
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
    public static function unguarded<T>((function(): T) $callback): T;
    public static function withoutEvents<T>((function(): T) $callback): T;
}
