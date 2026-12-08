namespace Illuminate\Foundation\Events;

// Dispatched by vendor:publish after a tag's files are published, with
// the published paths keyed by source path.
final class VendorTagPublished {
    use Dispatchable;

    public function __construct(
        public ?string $tag,
        public dict<string, string> $paths,
    ) {}

    public static function dispatcher(
    ): \Illuminate\Events\Dispatcher<VendorTagPublished> {
        return \HackCompat\Foundation\FoundationEvents::instance()
            ->vendorTagPublished;
    }
}
