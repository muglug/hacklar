namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Log\{Logger, LogManager};

// The named log channel, from the container's log manager. Laravel's
// $name argument renames the channel's Monolog logger; Logger here has no
// name to change, so it is left out.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Log
    implements \Illuminate\Contracts\Container\ContextualAttribute<Logger> {
    public function __construct(public ?string $channel = null) {}

    public function resolve(Container $container): Logger {
        return $container->make<LogManager>()->channel($this->channel);
    }
}
