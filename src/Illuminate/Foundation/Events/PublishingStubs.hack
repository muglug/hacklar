namespace Illuminate\Foundation\Events;

// Dispatched by stub:publish; listeners add stubs to publish, keyed by
// source path, with their published file names.
final class PublishingStubs {
    use Dispatchable;

    public function __construct(public dict<string, string> $stubs) {}

    // Add a new stub to be published.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function add(string $path, string $name): this {
        $this->stubs[$path] = $name;
        return $this;
    }

    public static function dispatcher(
    ): \Illuminate\Events\Dispatcher<PublishingStubs> {
        return \HackCompat\Foundation\FoundationEvents::instance()
            ->publishingStubs;
    }
}
