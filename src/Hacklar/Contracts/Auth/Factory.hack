namespace Hacklar\Contracts\Auth;

use type Hacklar\Http\Request;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for application auth factories. */
interface Factory<TUser as nonnull> {
    public function guard(
        ?string $name = null,
        ?Request $request = null,
    ): Guard<TUser>;

    public function shouldUse(Request $request, ?string $name): void;
}
