namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\Str;

final class LogBroadcaster extends Broadcaster {
    // Create a new broadcaster instance.
    public function __construct(protected \Illuminate\Log\Logger $logger) {}

    public async function auth(
        \Illuminate\Http\Request $_request,
    ): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $_request,
        mixed $_result,
    ): Awaitable<mixed> {
        return null;
    }

    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        $channels = Str\join($this->formatChannels($channels), ', ');
        $encoded = \json_encode($payload, \JSON_PRETTY_PRINT);
        $this->logger->info(
            'Broadcasting ['.
            $event.
            '] on channels ['.
            $channels.
            '] with payload:'.
            \PHP_EOL.
            ($encoded is string ? $encoded : ''),
        );
    }
}
