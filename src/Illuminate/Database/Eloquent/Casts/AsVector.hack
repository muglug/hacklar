namespace Illuminate\Database\Eloquent\Casts;

use namespace HH\Lib\Vec;
use type HackCompat\Database\{PureJson, ValueCast};
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;

/**
 * Laravel's AsVector: an embedding column as a list of floats, stored as
 * JSON text. MariaDB's binary vector format and PostgreSQL are not
 * supported drivers here.
 */
final abstract class AsVector {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $_arguments = vec[],
    ): CastsAttributes<?string, vec<float>> {
        return new ValueCast(
            (?string $value) ==> {
                $data = Json::decode($value);
                if (!$data is Traversable<_>) return vec[];
                return Vec\map($data, $item ==> (float)($item as num));
            },
            (vec<float> $value)[] ==> PureJson::encode($value),
        );
    }
}
