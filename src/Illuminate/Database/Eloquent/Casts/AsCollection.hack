namespace Illuminate\Database\Eloquent\Casts;

use type HackCompat\Database\{PureJson, ValueCast};
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Support\Collection;

/**
 * Laravel's AsCollection: a JSON column as a Support\Collection. Laravel's
 * using() and of() name a collection subclass or item class as strings for
 * the casts array; here map() takes a typed item callback instead.
 */
final abstract class AsCollection {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $_arguments = vec[],
    ): CastsAttributes<?string, Collection<arraykey, mixed>> {
        return self::map(($item) ==> $item, ($item)[] ==> $item);
    }

    // A collection whose items are mapped from and back to their JSON form.
    public static function map<T>(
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
