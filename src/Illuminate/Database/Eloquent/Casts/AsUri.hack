namespace Illuminate\Database\Eloquent\Casts;

use type HackCompat\Database\ValueCast;
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Support\Uri;

// Laravel's AsUri: a text column as a Uri.
final abstract class AsUri {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $_arguments = vec[],
    ): CastsAttributes<?string, Uri> {
        return new ValueCast(
            (?string $value) ==> new Uri($value ?? ''),
            (Uri $value)[] ==> $value->toString(),
        );
    }
}
