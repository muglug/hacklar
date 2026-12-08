namespace Illuminate\View\Concerns;

use namespace HH\Lib\{C, Str, Vec};

/**
 * Laravel's ManagesStacks; pushes are captured with output buffering. The
 * render count that keys each push is declared here, where Laravel's
 * trait reads the factory's.
 */
trait ManagesStacks {
    // The number of active rendering operations.
    protected int $renderCount = 0;

    // All of the finished, captured push sections.
    protected dict<string, dict<int, string>> $pushes = dict[];

    // All of the finished, captured prepend sections.
    protected dict<string, dict<int, string>> $prepends = dict[];

    // The stack of in-progress push sections.
    protected vec<string> $pushStack = vec[];

    // Start injecting content into a push section.
    public function startPush(string $section, string $content = ''): void {
        if ($content === '') {
            if (\ob_start()) {
                $this->pushStack[] = $section;
            }
        } else {
            $this->extendPush($section, $content);
        }
    }

    // Stop injecting content into a push section.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function stopPush(): string {
        $last = $this->popPushStack(
            'Cannot end a push stack without first starting one.',
        );
        $this->extendPush($last, \ob_get_clean() as string);
        return $last;
    }

    private function popPushStack(string $message): string {
        if (C\is_empty($this->pushStack)) {
            throw new \InvalidArgumentException($message);
        }

        $last = C\lastx($this->pushStack);
        $this->pushStack =
            Vec\take($this->pushStack, C\count($this->pushStack) - 1);
        return $last;
    }

    // Append content to a given push section.
    protected function extendPush(string $section, string $content): void {
        $pushes = $this->pushes[$section] ?? dict[];
        $pushes[$this->renderCount] =
            ($pushes[$this->renderCount] ?? '').$content;
        $this->pushes[$section] = $pushes;
    }

    // Start prepending content into a push section.
    public function startPrepend(string $section, string $content = ''): void {
        if ($content === '') {
            if (\ob_start()) {
                $this->pushStack[] = $section;
            }
        } else {
            $this->extendPrepend($section, $content);
        }
    }

    // Stop prepending content into a push section.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function stopPrepend(): string {
        $last = $this->popPushStack(
            'Cannot end a prepend operation without first starting one.',
        );
        $this->extendPrepend($last, \ob_get_clean() as string);
        return $last;
    }

    // Prepend content to a given stack.
    protected function extendPrepend(string $section, string $content): void {
        $prepends = $this->prepends[$section] ?? dict[];
        $prepends[$this->renderCount] =
            $content.($prepends[$this->renderCount] ?? '');
        $this->prepends[$section] = $prepends;
    }

    // Get the string contents of a push section.
    public function yieldPushContent(
        string $section,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $default = '',
    ): string {
        if ($this->isStackEmpty($section)) {
            return $default;
        }

        $output = '';

        $prepends = $this->prepends[$section] ?? null;
        if ($prepends is nonnull) {
            $output .= Str\join(Vec\reverse($prepends), '');
        }

        $pushes = $this->pushes[$section] ?? null;
        if ($pushes is nonnull) {
            $output .= Str\join($pushes, '');
        }

        return $output;
    }

    // Determine if the stack has any content in it.
    public function isStackEmpty(string $section): bool {
        return !C\contains_key($this->pushes, $section) &&
            !C\contains_key($this->prepends, $section);
    }

    // Flush all of the stacks.
    public function flushStacks(): void {
        $this->pushes = dict[];
        $this->prepends = dict[];
        $this->pushStack = vec[];
    }
}
