namespace Illuminate\Contracts\Validation;

use type Illuminate\Http\Request;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Keep Laravel's validation lifecycle contract. */
interface ValidatesWhenResolved<+T> {
    public function validateResolved(Request $request): Awaitable<T>;
}
