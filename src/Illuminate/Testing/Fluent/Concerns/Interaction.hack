namespace Illuminate\Testing\Fluent\Concerns;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Support\Str;
use type Illuminate\Testing\Assert as PHPUnit;
use type Illuminate\Testing\Fluent\AssertableJson;

trait Interaction {
    abstract protected function prop(?string $key = null): mixed;

    abstract protected function dotPath(string $key = ''): string;

    // The list of interacted properties, as strings.
    protected keyset<string> $interacted = keyset[];

    // Marks the property as interacted.
    protected function interactsWith(string $key): void {
        $this->interacted[] = Str::before($key, '.');
    }

    // Asserts that all properties have been interacted with.
    public function interacted(): void {
        $path = $this->dotPath();
        PHPUnit::assertSame(
            vec[],
            Vec\filter(
                Vec\map(
                    Vec\keys(self::props($this->prop())),
                    $key ==> (string)$key,
                ),
                $key ==> !C\contains_key($this->interacted, $key),
            ),
            $path !== ''
                ? 'Unexpected properties were found in scope ['.$path.'].'
                : 'Unexpected properties were found on the root level.',
        );
    }

    // Disables the interaction check.
    public function etc(): this {
        $this->interacted = keyset(Vec\map(
            Vec\keys(self::props($this->prop())),
            $key ==> (string)$key,
        ));
        return $this;
    }

    private static function props(
        mixed $props,
    ): KeyedContainer<arraykey, mixed> {
        return $props is KeyedContainer<_, _> ? $props : vec[];
    }
}
