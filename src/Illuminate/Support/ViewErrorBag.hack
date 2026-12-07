namespace Illuminate\Support;

use type Illuminate\Contracts\Support\MessageBag as MessageBagContract;

/**
 * Laravel's Illuminate\Support\ViewErrorBag: the named message bags shared
 * with views as $errors. Laravel's __call (forwarding to the default bag)
 * and __get/__set (bags as properties) are magic and not ported; call
 * getBag('default') and getBag/put instead.
 */
final class ViewErrorBag implements \Countable, \StringishObject {
    // The array of the view error bags.
    protected dict<string, MessageBagContract> $bags = dict[];

    // Checks if a named MessageBag exists in the bags.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasBag(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $key = 'default',
    ): bool {
        return ($this->bags[$key] ?? null) is nonnull;
    }

    // Get a MessageBag instance from the bags.
    public function getBag(string $key): MessageBagContract {
        return $this->bags[$key] ?? new MessageBag();
    }

    // Get all the bags.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getBags(): dict<string, MessageBagContract> {
        return $this->bags;
    }

    // Add a new MessageBag instance to the bags.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function put(string $key, MessageBagContract $bag): this {
        $this->bags[$key] = $bag;

        return $this;
    }

    // Determine if the default message bag has any messages.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function any(): bool {
        return $this->count() > 0;
    }

    // Get the number of messages in the default bag.
    public function count(): int {
        return $this->getBag('default')->count();
    }

    // Convert the default bag to its string representation. Laravel casts
    // the bag to a string, which needs a Stringable bag.
    public function __toString(): string {
        return ($this->getBag('default') as \StringishObject)->__toString();
    }
}
