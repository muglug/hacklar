namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\C;

/**
 * Laravel's PreventsCircularRecursion. Laravel keys a call by its
 * backtrace through Onceable::tryFromTrace and keeps the stack in a
 * WeakMap; Hack has neither closure reflection nor that backtrace hash, so
 * the caller names the call, and the stack is kept per object identity
 * while a call is running. A repeated call on the same object returns the
 * default callback's result instead of recursing.
 */
trait PreventsCircularRecursion {
    private static dict<string, keyset<string>> $recursionCache = dict[];

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function withoutRecursion<T>(
        string $hash,
        (function(): T) $callback,
        (function(): T) $default,
    ): T {
        $stack = static::getRecursiveCallStack($this);
        if (C\contains_key($stack, $hash)) return $default();
        $object = \spl_object_hash($this) as string;
        $stack[] = $hash;
        self::$recursionCache[$object] = $stack;
        try {
            return $callback();
        } finally {
            self::clearRecursiveCall($object, $hash);
        }
    }

    // withoutRecursion for an async callback: the call stays marked until
    // the callback's awaitable finishes.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected async function withoutRecursionAsync<T>(
        string $hash,
        (function(): Awaitable<T>) $callback,
        (function(): Awaitable<T>) $default,
    ): Awaitable<T> {
        $stack = static::getRecursiveCallStack($this);
        if (C\contains_key($stack, $hash)) return await $default();
        $object = \spl_object_hash($this) as string;
        $stack[] = $hash;
        self::$recursionCache[$object] = $stack;
        try {
            return await $callback();
        } finally {
            self::clearRecursiveCall($object, $hash);
        }
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function clearRecursiveCallValue(
        nonnull $object,
        string $hash,
    ): void {
        self::clearRecursiveCall(\spl_object_hash($object) as string, $hash);
    }

    private static function clearRecursiveCall(
        string $object,
        string $hash,
    ): void {
        $stack = self::$recursionCache[$object] ?? keyset[];
        unset($stack[$hash]);
        if (C\is_empty($stack)) {
            unset(self::$recursionCache[$object]);
        } else {
            self::$recursionCache[$object] = $stack;
        }
    }

    // Laravel's getRecursionCache: the running calls of each object, keyed
    // by object identity.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function getRecursionCache(
    ): dict<string, keyset<string>> {
        return self::$recursionCache;
    }

    // Laravel's setRecursiveCallValue: marks the call as running on the
    // object. Laravel also stores the default's value; here the default
    // callback runs again on each repeated call.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function setRecursiveCallValue(
        nonnull $object,
        string $hash,
    ): void {
        $key = \spl_object_hash($object) as string;
        $stack = self::$recursionCache[$key] ?? keyset[];
        $stack[] = $hash;
        self::$recursionCache[$key] = $stack;
    }

    protected static function getRecursiveCallStack(
        nonnull $object,
    ): keyset<string> {
        return self::$recursionCache[\spl_object_hash($object) as string] ??
            keyset[];
    }
}
