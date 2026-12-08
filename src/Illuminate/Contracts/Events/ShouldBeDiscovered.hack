namespace Illuminate\Contracts\Events;

// Laravel's Illuminate\Contracts\Events\ShouldBeDiscovered: a listener
// class that reports whether event discovery should register it.
/* HAKANA_IGNORE[UnusedInterface] Laravel API for application listeners. */
interface ShouldBeDiscovered {
    public static function shouldBeDiscovered(): bool;
}
