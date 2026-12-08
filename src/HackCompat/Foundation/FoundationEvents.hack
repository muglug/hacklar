namespace HackCompat\Foundation;

use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Events\{
    LocaleUpdated,
    PublishingStubs,
    VendorTagPublished,
};

/**
 * The typed dispatchers of the Foundation events that Laravel sends
 * through its single event dispatcher. The application binds one as a
 * singleton; instance() reads the global container's, or a fresh set
 * when none is bound.
 */
final class FoundationEvents {
    public Dispatcher<LocaleUpdated> $locale;
    public Dispatcher<PublishingStubs> $publishingStubs;
    public Dispatcher<VendorTagPublished> $vendorTagPublished;

    public function __construct() {
        $this->locale = new Dispatcher<LocaleUpdated>();
        $this->publishingStubs = new Dispatcher<PublishingStubs>();
        $this->vendorTagPublished = new Dispatcher<VendorTagPublished>();
    }

    public static function instance(): FoundationEvents {
        $container = Container::getInstance();
        if (!$container->bound<FoundationEvents>())
            $container->instance<FoundationEvents>(new FoundationEvents());
        return $container->get<FoundationEvents>();
    }
}
