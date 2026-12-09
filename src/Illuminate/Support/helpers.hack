use namespace HH\Lib\{C, Str};
use type Illuminate\Support\{Sleep, Stringable};

// What throw_if() and throw_unless() throw: an exception, a callback that
// builds one, or a message for a RuntimeException.
case type ThrowableValue = \Throwable | (function(): \Throwable) | string;

// retry()'s attempts: a number of attempts, or the milliseconds to wait
// before each retry (one more attempt than waits).
case type RetryTimes = int | vec<int>;

// retry()'s wait: milliseconds, an interval, or a callback given the
// attempt and the exception that returns milliseconds.
case type RetrySleep = int | \DateInterval | (function(int, \Throwable): int);

/**
 * Laravel's Support helpers.php, where the helper has a typed meaning.
 * Hack differences: tap() without a callback returns the value (Laravel's
 * HigherOrderTapProxy forwards calls through __call); with() takes a
 * callback returning the value's type; when() and transform() take values
 * and callbacks, not Laravel's value() of arbitrary closures; throw_if()
 * and throw_unless() treat a string as the message of a RuntimeException
 * (class-name strings would need reflection to construct); retry() is
 * async because Sleep is; str() without an argument is an empty
 * Stringable rather than an anonymous Str proxy. value(), optional(),
 * literal(), object_get(), class_uses_recursive() and the lazy/proxy
 * helpers rely on dynamic calls or properties and are not ported; e() is
 * HackCompat\View\e, env() is Env::get().
 */

// Determine if the given value is "blank".
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function blank(mixed $value): bool {
    if ($value is null) return true;
    if ($value is string) return Str\trim($value) === '';
    if ($value is num || $value is bool) return false;
    if ($value is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>)
        return false;
    if ($value is \Countable) return $value->count() === 0;
    if ($value is Container<_>) return C\is_empty($value);
    if ($value is \StringishObject)
        return Str\trim($value->__toString()) === '';
    return false;
}

// Determine if a value is "filled".
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function filled(mixed $value): bool {
    return !blank($value);
}

// Get the class "basename" of the given object / class.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function class_basename(mixed $class): string {
    $name = \is_object($class) ? \get_class($class) : (string)$class;
    return \basename(Str\replace($name, '\\', '/'));
}

// Replace a given pattern with each value in the array in sequentially.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function preg_replace_array(
    string $pattern,
    vec<string> $replacements,
    string $subject,
): string {
    $remaining = new \HH\Lib\Ref($replacements);
    $_count = 0;
    return \preg_replace_callback(
        $pattern,
        (mixed $_) ==> {
            $next = C\first($remaining->value);
            if ($next is null) return '';
            $remaining->value = \HH\Lib\Vec\drop($remaining->value, 1);
            return $next;
        },
        $subject,
        -1,
        inout $_count,
    ) as string;
}

// Retry an operation a given number of times.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
async function retry<T>(
    RetryTimes $times,
    (function(int): Awaitable<T>) $callback,
    RetrySleep $sleepMilliseconds = 0,
    ?(function(\Throwable): bool) $when = null,
): Awaitable<T> {
    $attempts = 0;
    $backoff = vec[];
    if ($times is vec<_>) {
        $backoff = $times;
        $times = C\count($times) + 1;
    }
    while (true) {
        $attempts++;
        $times--;
        try {
            return await $callback($attempts);
        } catch (\Throwable $e) {
            if ($times < 1 || ($when is nonnull && !$when($e))) throw $e;
            $sleep = $backoff[$attempts - 1] ?? $sleepMilliseconds;
            if ($sleep is \DateInterval) {
                await Sleep::for($sleep)->goodnight();
            } else {
                $milliseconds = $sleep is int ? $sleep : $sleep($attempts, $e);
                if ($milliseconds !== 0)
                    await Sleep::usleep($milliseconds * 1000)->goodnight();
            }
        }
    }
}

// Get a new stringable object from the given string.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function str(?string $string = null): Stringable {
    return new Stringable($string ?? '');
}

// Call the given callback with the given value then return the value.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function tap<T>(T $value, ?(function(T): mixed) $callback = null): T {
    if ($callback is nonnull) $callback($value);
    return $value;
}

// Throw the given exception if the given condition is true.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function throw_if<T>(
    T $condition,
    ThrowableValue $exception = 'RuntimeException',
): T {
    if (\HackCompat\Support\truthy($condition)) {
        if ($exception is \Throwable) throw $exception;
        if ($exception is string)
            throw $exception === 'RuntimeException'
                ? new \RuntimeException()
                : new \RuntimeException($exception);
        throw $exception();
    }
    return $condition;
}

// Throw the given exception unless the given condition is true.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function throw_unless<T>(
    T $condition,
    ThrowableValue $exception = 'RuntimeException',
): T {
    if (!\HackCompat\Support\truthy($condition)) throw_if(true, $exception);
    return $condition;
}

// Transform the given value if it is present, else return the default (or
// the default callback's result for the value).
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function transform<T, TResult>(
    T $value,
    (function(T): TResult) $callback,
    ?TResult $default = null,
): ?TResult {
    return filled($value) ? $callback($value) : $default;
}

// Return the given value, optionally passed through the given callback.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function with<T>(T $value, ?(function(T): T) $callback = null): T {
    return $callback is null ? $value : $callback($value);
}
