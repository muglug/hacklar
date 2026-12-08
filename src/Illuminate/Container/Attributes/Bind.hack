namespace Illuminate\Container\Attributes;

use namespace HH\Lib\{C, Vec};

/**
 * Binds an interface to the concrete class the container resolves for it,
 * in the given environments ('*' for any).
 *
 * The container reads it once, the first time it resolves the interface
 * without a binding, and binds the interface to whatever the container
 * resolves for the concrete class. That class still needs its own factory:
 * the container never builds a class from its name. Hack attributes do not
 * repeat, so a class has one Bind; Laravel's BindWhen is left out because
 * an attribute argument cannot be a closure.
 */
final class Bind implements \HH\ClassAttribute {
    public vec<string> $environments;

    public function __construct(
        public classname<nonnull> $concrete,
        vec<string> $environments = vec['*'],
    ) {
        $environments = Vec\filter($environments, $name ==> $name !== '');
        if (C\is_empty($environments))
            throw new \InvalidArgumentException(
                'The environment property must be set and cannot be empty.',
            );
        $this->environments = $environments;
    }
}
