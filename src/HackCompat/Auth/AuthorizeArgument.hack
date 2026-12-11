namespace HackCompat\Auth;

use type Illuminate\Http\Request;

/**
 * One of Laravel's Authorize middleware model arguments, typed. Laravel
 * reads each string argument by rule (a name with a backslash is a class
 * name, else the route parameter of that name, else a quoted literal, else
 * null); here the caller says which it is, and the argument resolves per
 * request as Laravel's getModel() does.
 */
final class AuthorizeArgument {
    private function __construct(
        private (function(Request): mixed) $resolver,
    ) {}

    // Laravel's bare name: the route parameter's (bound) value, null when the
    // request's route has no such parameter.
    public static function route(string $parameter): AuthorizeArgument {
        return new self($request ==> $request->route()?->parameter($parameter));
    }

    // Laravel's backslashed name: the class name itself, for a policy.
    public static function className(
        classname<mixed> $class,
    ): AuthorizeArgument {
        return new self($_ ==> $class);
    }

    // Laravel's quoted literal, its "null", or a model instance passed to
    // handle().
    public static function value(mixed $value): AuthorizeArgument {
        return new self($_ ==> $value);
    }

    public function resolve(Request $request): mixed {
        return ($this->resolver)($request);
    }
}
