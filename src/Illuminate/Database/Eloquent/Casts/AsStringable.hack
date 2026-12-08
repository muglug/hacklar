namespace Illuminate\Database\Eloquent\Casts;

use type HackCompat\Database\ValueCast;
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Support\Stringable;

// Laravel's AsStringable: a text column as a Stringable.
final abstract class AsStringable {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $_arguments = vec[],
    ): CastsAttributes<?string, Stringable> {
        return new ValueCast(
            (?string $value) ==> new Stringable($value ?? ''),
            (Stringable $value)[] ==> $value->toString(),
        );
    }
}
