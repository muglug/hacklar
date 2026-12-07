namespace Illuminate\Log\Events;

// Passed to Logger::listen callbacks after each message is written.
final class MessageLogged {
    public function __construct(
        public \Hacklar\LogLevel $level,
        public string $message,
        public dict<string, mixed> $context = dict[],
    ) {}
}
