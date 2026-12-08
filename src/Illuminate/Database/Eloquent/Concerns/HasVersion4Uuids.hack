namespace Illuminate\Database\Eloquent\Concerns;

use type Illuminate\Support\Str;

trait HasVersion4Uuids {
    use HasUuids;

    public function newUniqueId(): ?string {
        return Str::orderedUuid();
    }
}
