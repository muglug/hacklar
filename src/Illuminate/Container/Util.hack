namespace Illuminate\Container;

/**
 * The container's helpers.
 *
 * unwrapIfClosure() is left out: Hack cannot call a closure of unknown
 * signature without dynamic calls. getContextualAttributeFromDependency()
 * is left out: it finds any attribute implementing ContextualAttribute on
 * a parameter, and Hack's reflection only looks attributes up by their
 * exact class.
 */
final abstract class Util {
    // A list as is, null as an empty list, and anything else in a list.
    public static function arrayWrap(mixed $value): vec<mixed> {
        if ($value is null) return vec[];
        if ($value is AnyArray<_, _>) return vec($value);
        return vec[$value];
    }

    // The class a parameter is typed with, or null for a builtin type.
    public static function getParameterClassName(
        \ReflectionParameter $parameter,
    ): ?string {
        $type = $parameter->getType();
        if ($type is null || $type->isBuiltin()) return null;
        $name = $type->__toString();
        if (\HH\Lib\Str\starts_with($name, '?'))
            $name = \HH\Lib\Str\strip_prefix($name, '?');
        $class = $parameter->getDeclaringClass();
        if ($class is nonnull) {
            if ($name === 'self') return $class->getName();
            if ($name === 'parent') {
                $parent = $class->getParentClass();
                if ($parent is \ReflectionClass) return $parent->getName();
            }
        }
        return $name;
    }
}
