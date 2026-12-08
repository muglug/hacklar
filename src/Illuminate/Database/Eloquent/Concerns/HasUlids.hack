namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\Str as Text;
use type Illuminate\Support\Str;

trait HasUlids {
    use HasUniqueStringIds;

    public function newUniqueId(): ?string {
        return Text\lowercase(Str::ulid());
    }

    protected function isValidUniqueId(mixed $value): bool {
        return Str::isUlid($value);
    }
}
