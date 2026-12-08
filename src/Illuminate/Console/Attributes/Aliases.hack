namespace Illuminate\Console\Attributes;

// Other names a command answers to. Laravel takes an array; Hack
// attributes take the names as arguments.
final class Aliases implements \HH\ClassAttribute {
    public vec<string> $aliases;

    public function __construct(string ...$aliases)[] {
        $this->aliases = vec($aliases);
    }
}
