namespace Illuminate\Support;

use namespace HH\Lib\C;
use type HackCompat\Support\ResolvedInstance;

// A memoized result and the objects its callback used.
// The value is boxed in a ResolvedInstance<T>, which `as` can check.
type OnceValue = shape('value' => nonnull, 'objects' => vec<nonnull>);

/**
 * Laravel's Once: memoized Onceable results, per object and hash.
 *
 * Laravel keys results by object in a WeakMap and holds the used objects
 * through WeakReferences, so a result goes when its object does. HHVM has
 * neither, so results are keyed by spl_object_hash() and hold their
 * objects until flush(), which keeps a hash from being reused by another
 * object while its result is stored. value() takes the result type as a
 * reified type argument, which callers give explicitly
 * (value<int>($onceable)), so the memoized result is checked against it.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Once {
    private static ?Once $instance = null;

    private static bool $enabled = true;

    // Results by owner (spl_object_hash, or '' for static calls), then hash.
    private dict<string, dict<string, OnceValue>> $values = dict[];

    // The owners whose results are stored, kept so their hashes stay theirs.
    private dict<string, nonnull> $owners = dict[];

    private function __construct() {}

    public static function instance(): Once {
        $instance = self::$instance ?? new Once();
        self::$instance = $instance;
        return $instance;
    }

    // The onceable's memoized result, calling it the first time.
    public function value<reify T>(Onceable<T> $onceable): T {
        if (!self::$enabled) return ($onceable->callable)();
        $object = $onceable->object;
        $owner = $object is null ? '' : \spl_object_hash($object) as string;
        $hash = $onceable->hash;
        $objects = $onceable->objects();
        $stored = $this->values[$owner][$hash] ?? null;
        if (
            $stored is nonnull &&
            self::usesSameObjects($stored['objects'], $objects)
        )
            return ($stored['value'] as ResolvedInstance<T>)->value;
        $value = ($onceable->callable)();
        if ($object is nonnull) $this->owners[$owner] = $object;
        $this->values[$owner] ??= dict[];
        $this->values[$owner][$hash] = shape(
            'value' => new ResolvedInstance<T>($value),
            'objects' => $objects,
        );
        return $value;
    }

    protected static function usesSameObjects(
        vec<nonnull> $references,
        vec<nonnull> $objects,
    ): bool {
        if (C\count($references) !== C\count($objects)) return false;
        foreach ($objects as $key => $object) {
            /* HAKANA_IGNORE[StrictObjectEquality] Laravel compares object identity. */
            if ($references[$key] !== $object) return false;
        }
        return true;
    }

    public static function enable(): void {
        self::$enabled = true;
    }

    public static function disable(): void {
        self::$enabled = false;
    }

    public static function flush(): void {
        self::$instance = null;
    }
}
