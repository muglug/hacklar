namespace Illuminate\Broadcasting;

use type Illuminate\Contracts\Broadcasting\ShouldBroadcast;

/**
 * Laravel's FakePendingBroadcast: a pending broadcast that broadcasts
 * nothing, which Laravel's broadcast_if and broadcast_unless helpers
 * return when the condition fails. Its via() and toOthers() do nothing,
 * and dispatch() (Laravel's destructor) sends nothing. Hack properties
 * must be initialized, so the parent holds an unused dispatcher and an
 * anonymous event on no channels where Laravel leaves them unset.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class FakePendingBroadcast extends PendingBroadcast {
    // Create a new pending broadcast instance.
    public function __construct() {
        parent::__construct(
            new \Illuminate\Events\Dispatcher<ShouldBroadcast>(),
            new AnonymousEvent(vec[]),
        );
    }

    // Broadcast the event using a specific broadcaster.
    <<__Override>>
    /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
    public function via(?string $connection = null): this {
        return $this;
    }

    // Broadcast the event to everyone except the current user.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    <<__Override>>
    /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
    public function toOthers(?\Illuminate\Http\Request $request = null): this {
        return $this;
    }

    // Laravel's destructor: there is nothing to broadcast.
    <<__Override>>
    public async function dispatch(
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<void> {}
}
