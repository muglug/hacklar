namespace Illuminate\Routing\Exceptions;

use namespace HH\Lib\{C, Str};

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class UrlGenerationException extends \Exception {
    // Create a new exception for missing route parameters.
    public static function forMissingParameters(
        \Illuminate\Routing\Route $route,
        vec<string> $parameters = vec[],
    ): UrlGenerationException {
        $parameterLabel =
            \Illuminate\Support\Str::plural('parameter', C\count($parameters));
        $message = 'Missing required '.
            $parameterLabel.
            ' for [Route: '.
            ($route->getName() ?? '').
            '] [URI: '.
            $route->uri().
            ']';
        if (!C\is_empty($parameters))
            $message .= ' [Missing '.
                $parameterLabel.
                ': '.
                Str\join($parameters, ', ').
                ']';
        return new UrlGenerationException($message.'.');
    }
}
