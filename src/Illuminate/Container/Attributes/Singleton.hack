namespace Illuminate\Container\Attributes;

// Marks a class the container shares: a binding of it keeps the first
// instance resolved, as singleton() does.
final class Singleton implements \HH\ClassAttribute {}
