namespace Illuminate\Database\Eloquent\Concerns;

use type Illuminate\Support\Str;

// Version 7 (time-ordered) UUID primary keys, as Laravel's HasUuids.
trait HasUuids {
    use HasUniqueStringIds;

    public function newUniqueId(): ?string {
        return Str::uuid7();
    }

    protected function isValidUniqueId(mixed $value): bool {
        return Str::isUuid($value);
    }
}
