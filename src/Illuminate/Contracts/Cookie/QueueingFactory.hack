namespace Illuminate\Contracts\Cookie;

use type HackCompat\Http\Cookie;

// Laravel's Illuminate\Contracts\Cookie\QueueingFactory. Laravel's
// queue(...$parameters) also accepts make()'s arguments; here it takes a
// made Cookie.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel cookie contract. */
interface QueueingFactory extends Factory {
    // Queue a cookie to send with the next response.
    public function queue(Cookie $cookie): void;

    // Remove a cookie from the queue.
    public function unqueue(string $name, ?string $path = null): void;

    // Get the cookies which have been queued for the next request.
    public function getQueuedCookies(): vec<Cookie>;
}
