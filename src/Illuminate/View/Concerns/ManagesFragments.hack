namespace Illuminate\View\Concerns;

use namespace HH\Lib\{C, Vec};

// Laravel's ManagesFragments; fragments are captured with output buffering.
trait ManagesFragments {
    // All of the captured, rendered fragments.
    protected dict<string, string> $fragments = dict[];

    // The stack of in-progress fragment renders.
    protected vec<string> $fragmentStack = vec[];

    // Start injecting content into a fragment.
    public function startFragment(string $fragment): void {
        if (\ob_start()) {
            $this->fragmentStack[] = $fragment;
        }
    }

    // Stop injecting content into a fragment.
    public function stopFragment(): string {
        if (C\is_empty($this->fragmentStack)) {
            throw new \InvalidArgumentException(
                'Cannot end a fragment without first starting one.',
            );
        }

        $last = C\lastx($this->fragmentStack);
        $this->fragmentStack =
            Vec\take($this->fragmentStack, C\count($this->fragmentStack) - 1);

        $contents = \ob_get_clean() as string;
        $this->fragments[$last] = $contents;

        return $contents;
    }

    // Get the contents of a fragment.
    public function getFragment(
        string $name,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $default = null,
    ): ?string {
        return $this->getFragments()[$name] ?? $default;
    }

    // Get the entire array of rendered fragments.
    public function getFragments(): dict<string, string> {
        return $this->fragments;
    }

    // Flush all of the fragments.
    public function flushFragments(): void {
        $this->fragments = dict[];
        $this->fragmentStack = vec[];
    }
}
