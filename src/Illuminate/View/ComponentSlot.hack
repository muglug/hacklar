namespace Illuminate\View;

use namespace HH\Lib\{Regex, Str};

// hasActualContent() takes a callback, or the name of a function such as
// "trim".
case type SlotContentCallback = string | (function(string): string);

/**
 * Laravel's ComponentSlot. hasActualContent() takes a callback or a
 * function name; Laravel's filter_var(FILTER_CALLBACK) call becomes a
 * direct call.
 */
final class ComponentSlot
    implements \Illuminate\Contracts\Support\Htmlable, \StringishObject {
    // The slot attribute bag.
    public ComponentAttributeBag $attributes;

    // Create a new slot instance.
    public function __construct(
        private string $contents = '',
        dict<string, mixed> $attributes = dict[],
    ) {
        $this->attributes = new ComponentAttributeBag($attributes);
    }

    // Set the extra attributes that the slot should make available.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withAttributes(dict<string, mixed> $attributes): this {
        $this->attributes = new ComponentAttributeBag($attributes);

        return $this;
    }

    // Get the slot's HTML string.
    public function toHtml(): string {
        return $this->contents;
    }

    // Determine if the slot is empty.
    public function isEmpty(): bool {
        return $this->contents === '';
    }

    // Determine if the slot is not empty.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    // Determine if the slot has non-comment content.
    public function hasActualContent(
        ?SlotContentCallback $callable = null,
    ): bool {
        if ($callable is string) {
            if (!\function_exists($callable)) {
                throw new \InvalidArgumentException('Callable does not exist.');
            }
            // Laravel calls a function by name, such as "trim".
            $function = \HH\dynamic_fun($callable);
            /* HH_IGNORE[12039] Called by name. */
            return $function($this->contents) !== '';
        }

        $callable ??= (string $input) ==>
            Str\trim(Regex\replace($input, re"/<!--([\s\S]*?)-->/", ''));

        return $callable($this->contents) !== '';
    }

    // Get the slot's HTML string.
    public function __toString(): string {
        return $this->toHtml();
    }
}
