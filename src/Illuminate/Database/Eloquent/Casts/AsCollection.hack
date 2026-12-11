namespace Illuminate\Database\Eloquent\Casts;

use type HackCompat\Database\{PureJson, ValueCast};
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Support\Collection;

/**
 * Laravel's AsCollection: a JSON column as a Support\Collection. Laravel's
 * of() names an item class or callback as a string for the casts array;
 * here of() takes typed callbacks that map each item from and back to its
 * JSON form. using(), which names a Collection subclass, is left out.
 */
final abstract class AsCollection {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        vec<string> $arguments,
    ): CastsAttributes<?string, Collection<arraykey, mixed>> {
        return self::of(($item) ==> $item, ($item)[] ==> $item);
    }

    // A collection whose items are mapped from and back to their JSON form.
    public static function of<T>(
        (function(mixed): T) $from,
        (function(T)[]: mixed) $to,
    ): CastsAttributes<?string, Collection<arraykey, T>> {
        return new ValueCast(
            (?string $value) ==> {
                $data = Json::decode($value);
                $items = dict[];
                if ($data is KeyedContainer<_, _>) {
                    foreach ($data as $key => $item)
                        $items[$key] = $from($item);
                }
                return new Collection($items);
            },
            (Collection<arraykey, T> $value)[] ==> {
                $items = dict[];
                foreach ($value->all() as $key => $item)
                    $items[$key] = $to($item);
                return PureJson::encode($items);
            },
        );
    }
}
