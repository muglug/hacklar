namespace Illuminate\Routing\Attributes\Controllers;

use namespace HH\Lib\{C, Str};

/**
 * Laravel's Authorize attribute. Laravel's Authorize::using() builds the
 * 'can:ability,models' middleware string; the Hack Authorize middleware is
 * an instance over a typed gate, so the attribute names the same string as
 * a middleware alias, which the application registers with
 * aliasMiddleware('can:ability,models', $authorize->using('ability')).
 */
final class Authorize extends Middleware {
    public function __construct(
        string $ability,
        ControllerMiddlewareNames $models = vec[],
        ?vec<string> $only = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<string> $except = null,
    ) {
        $models = $models is string ? vec[$models] : $models;
        parent::__construct(
            'can:'.
            $ability.
            (C\is_empty($models) ? '' : ','.Str\join($models, ',')),
            $only,
            $except,
        );
    }
}
