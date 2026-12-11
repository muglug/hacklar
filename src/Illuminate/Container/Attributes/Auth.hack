namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Auth\Guard;

// An auth guard, by name or the default, from the container's auth
// factory. Laravel resolves the 'auth' manager; the auth factory is
// generic on the user type, which the container erases, so this reads
// the factory the Auth facade's binding holds
// (HackCompat\Support\Facades\AuthBinding). Laravel also takes a UnitEnum
// guard name; Hack enums are their string values here.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Auth
    implements \Illuminate\Contracts\Container\ContextualAttribute<
        Guard<\Illuminate\Contracts\Auth\Authenticatable>,
    > {
    public function __construct(public ?string $guard = null) {}

    public function resolve(
        Container $container,
    ): Guard<\Illuminate\Contracts\Auth\Authenticatable> {
        return $container->make<\HackCompat\Support\Facades\AuthBinding>()
            ->value
            ->guard($this->guard);
    }
}
