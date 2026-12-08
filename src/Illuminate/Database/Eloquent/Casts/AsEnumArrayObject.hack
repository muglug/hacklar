namespace Illuminate\Database\Eloquent\Casts;

use namespace HH\Lib\Vec;
use type HackCompat\Database\{PureJson, ValueCast};
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;

/**
 * Laravel's AsEnumArrayObject: a JSON list of enum values as an
 * ArrayObject of enum members. of() takes the enum and returns the caster,
 * where Laravel returns a cast string; values that are not members are
 * rejected when read.
 */
final abstract class AsEnumArrayObject {
    public static function of<TEnum as arraykey>(
        \HH\enumname<TEnum> $enumName,
    ): CastsAttributes<?string, ArrayObject<arraykey, TEnum>> {
        $enum = \HH\classname_to_class($enumName);
        /* HAKANA_IGNORE[MixedAnyReturnStatement] assert() returns the enum's TEnum. */
        $member = (mixed $item): TEnum ==> $enum::assert($item);
        return new ValueCast(
            (?string $value) ==> {
                $data = Json::decode($value);
                $items = dict[];
                if ($data is KeyedContainer<_, _>) {
                    foreach ($data as $key => $item)
                        $items[$key] = $member($item);
                }
                return new ArrayObject($items);
            },
            (ArrayObject<arraykey, TEnum> $value)[] ==> PureJson::encode(
                Vec\map($value->getArrayCopy(), $item ==> $item),
            ),
        );
    }
}
