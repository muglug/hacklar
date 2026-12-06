namespace Lara;

use namespace HH\Lib\C;

// A container per application. Reified keys support binding an interface and
// preserve its result type when a handler resolves it.
final class Services {
  private dict<string, (function(Services): nonnull)> $factories = dict[];
  private dict<string, nonnull> $instances = dict[];
  private keyset<string> $resolving = keyset[];

  public function singleton<reify T as nonnull>(
    (function(Services): T) $factory,
  ): void {
    $key = (string)\HH\ReifiedGenerics\get_classname<T>();
    invariant(
      !C\contains_key($this->factories, $key),
      'Duplicate service %s',
      $key,
    );
    $this->factories[$key] = $factory;
  }

  public function get<<<__Enforceable>> reify T as nonnull>(): T {
    $key = (string)\HH\ReifiedGenerics\get_classname<T>();
    $existing = $this->instances[$key] ?? null;
    if ($existing is nonnull) return $existing as T;
    $factory = $this->factories[$key] ?? null;
    invariant($factory is nonnull, 'Unknown service %s', $key);
    invariant(
      !C\contains_key($this->resolving, $key),
      'Circular service dependency %s',
      $key,
    );
    $this->resolving[] = $key;
    try {
      $value = $factory($this) as T;
      $this->instances[$key] = $value;
      return $value;
    } finally {
      unset($this->resolving[$key]);
    }
  }
}
