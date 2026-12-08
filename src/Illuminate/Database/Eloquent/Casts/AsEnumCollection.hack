namespace Illuminate\Database\Eloquent\Casts;

use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Support\Collection;

/**
 * Laravel's AsEnumCollection: a JSON list of enum values as a Collection
 * of enum members. of() takes the enum and returns the caster.
 */
final abstract class AsEnumCollection {
    public static function of<TEnum as arraykey>(
        \HH\enumname<TEnum> $enumName,
    ): CastsAttributes<?string, Collection<arraykey, TEnum>> {
        $enum = \HH\classname_to_class($enumName);
        return AsCollection::map(
            (mixed $item) ==> $enum::assert($item),
            (TEnum $item)[] ==> $item,
        );
    }
}
