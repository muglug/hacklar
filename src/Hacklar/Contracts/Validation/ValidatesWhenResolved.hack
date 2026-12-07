namespace Hacklar\Contracts\Validation;

use type Hacklar\Http\Request;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Keep Laravel's validation lifecycle contract. */
interface ValidatesWhenResolved<+T> {
    public function validateResolved(Request $request): Awaitable<T>;
}
