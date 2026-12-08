namespace Illuminate\Contracts\Cookie;

use type HackCompat\Http\Cookie;

// Laravel's Illuminate\Contracts\Cookie\Factory.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel cookie contract. */
interface Factory {
    // Create a new cookie instance.
    public function make(
        string $name,
        ?string $value,
        int $minutes = 0,
        ?string $path = null,
        ?string $domain = null,
        ?bool $secure = null,
        bool $httpOnly = true,
        bool $raw = false,
        ?string $sameSite = null,
    ): Cookie;

    // Create a cookie that lasts "forever" (400 days).
    public function forever(
        string $name,
        string $value,
        ?string $path = null,
        ?string $domain = null,
        ?bool $secure = null,
        bool $httpOnly = true,
        bool $raw = false,
        ?string $sameSite = null,
    ): Cookie;

    // Expire the given cookie.
    public function forget(
        string $name,
        ?string $path = null,
        ?string $domain = null,
    ): Cookie;
}
