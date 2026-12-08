namespace HackCompat\Broadcasting;

// Laravel's optional shouldBroadcastNow(): whether the event skips the queue.
interface ShouldBroadcastNowWhen {
    public function shouldBroadcastNow(): bool;
}
