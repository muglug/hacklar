namespace Illuminate\Console\Attributes;

// Example usages of a command. Laravel repeats the attribute once per
// usage; Hack attributes cannot repeat, so it takes every usage.
final class Usage implements \HH\ClassAttribute {
    public vec<string> $usages;

    public function __construct(string ...$usages)[] {
        $this->usages = vec($usages);
    }
}
