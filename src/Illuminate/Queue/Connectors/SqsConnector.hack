namespace Illuminate\Queue\Connectors;

use namespace HH\Lib\Str;

/**
 * Opens an SqsQueue for a queue name, as Laravel's connector does from its
 * config: a queue name that is not already a URL becomes prefix/name plus
 * the suffix. The connector takes a signed HTTP client and the endpoint
 * where Laravel builds an SqsClient from credentials, and an optional
 * cache for payloads over SQS's size limit.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class SqsConnector implements ConnectorInterface {
    public function __construct(
        protected \Hacklar\HttpClient $http,
        protected string $endpoint,
        protected string $prefix = '',
        protected int $visibility = 30,
        protected string $group = '',
        protected ?\Illuminate\Cache\Repository $overflow = null,
        protected string $suffix = '',
    ) {}

    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $db,
        string $queue,
        bool $shortPoll,
    ): \Illuminate\Queue\SqsQueue {
        $url = Str\contains($queue, '://') || $this->prefix === ''
            ? $queue
            : Str\trim_right($this->prefix, '/').'/'.$queue.$this->suffix;
        return new \Illuminate\Queue\SqsQueue(
            $db,
            $this->http,
            $this->endpoint,
            $url,
            $this->visibility,
            $this->group,
            $this->overflow,
            null,
            false,
            $shortPoll,
        );
    }
}
