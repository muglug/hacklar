namespace Illuminate\Database\Eloquent\Casts;

use type HackCompat\Database\{PureJson, ValueCast};
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;

/**
 * Laravel's AsArrayObject: a JSON column as a mutable ArrayObject. Bind the
 * returned caster with getClassCastableAttributeValue(). A null column
 * reads as an empty object, since cast values are nonnull here; the stored
 * JSON is written by a pure encoder (see PureJson).
 */
final abstract class AsArrayObject {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $_arguments = vec[],
    ): CastsAttributes<?string, ArrayObject<arraykey, mixed>> {
        return new ValueCast(
            (?string $value) ==> {
                $data = Json::decode($value);
                return new ArrayObject(
                    $data is KeyedContainer<_, _> ? dict($data) : dict[],
                );
            },
            (ArrayObject<arraykey, mixed> $value)[] ==>
                PureJson::encode($value->getArrayCopy()),
        );
    }
}
