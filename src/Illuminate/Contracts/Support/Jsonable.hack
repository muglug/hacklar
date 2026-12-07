namespace Illuminate\Contracts\Support;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for objects that convert to JSON. */
interface Jsonable {
    public function toJson(int $options = 0): string;
}
