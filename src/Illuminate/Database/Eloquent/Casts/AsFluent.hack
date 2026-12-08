namespace Illuminate\Database\Eloquent\Casts;

use type HackCompat\Database\{PureJson, ValueCast};
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Support\Fluent;

// Laravel's AsFluent: a JSON column as a Fluent object.
final abstract class AsFluent {
    public static function castUsing(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $_arguments = vec[],
    ): CastsAttributes<?string, Fluent> {
        return new ValueCast(
            (?string $value) ==> {
                $data = Json::decode($value);
                return new Fluent(
                    $data is KeyedContainer<_, _> ? dict($data) : dict[],
                );
            },
            (Fluent $value)[] ==> PureJson::encode($value->getAttributes()),
        );
    }
}
