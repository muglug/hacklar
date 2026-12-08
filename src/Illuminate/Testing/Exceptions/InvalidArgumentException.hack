namespace Illuminate\Testing\Exceptions;

use namespace HH\Lib\{C, Str};

// Laravel's InvalidArgumentException extends PHPUnit's Exception, a
// RuntimeException.
final class InvalidArgumentException extends \RuntimeException {
    public static function create(
        int $argument,
        string $type,
    ): InvalidArgumentException {
        $stack = \debug_backtrace();
        $frame = $stack[1] ?? dict[];
        $function = (string)($frame['function'] ?? '');
        $class = $frame['class'] ?? null;
        if ($class is string) $function = $class.'::'.$function;
        return new InvalidArgumentException(Str\format(
            'Argument #%d of %s() must be %s %s',
            $argument,
            $function,
            C\contains(
                vec['a', 'e', 'i', 'o', 'u'],
                Str\slice(Str\lowercase($type), 0, 1),
            )
                ? 'an'
                : 'a',
            $type,
        ));
    }
}
