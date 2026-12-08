namespace HackCompat\Database;

// The soft-delete methods that bin/models generates on the queries of
// soft-deleting models. Laravel's SoftDeletingScope adds them to the builder
// as macros, which MorphTo checks for with hasMacro().
interface SoftDeletingQuery {
    public function withTrashed(bool $withTrashed = true): this;
    public function withoutTrashed(): this;
    public function onlyTrashed(): this;
}
