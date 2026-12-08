namespace Illuminate\Log;

/**
 * Laravel's Illuminate\Log\ParsesLogConfiguration. Levels parse into
 * Hacklar\LogLevel rather than Monolog's Level.
 */
trait ParsesLogConfiguration {
    // The Log levels.
    protected dict<string, \Hacklar\LogLevel> $levels = dict[
        'debug' => \Hacklar\LogLevel::DEBUG,
        'info' => \Hacklar\LogLevel::INFO,
        'notice' => \Hacklar\LogLevel::NOTICE,
        'warning' => \Hacklar\LogLevel::WARNING,
        'error' => \Hacklar\LogLevel::ERROR,
        'critical' => \Hacklar\LogLevel::CRITICAL,
        'alert' => \Hacklar\LogLevel::ALERT,
        'emergency' => \Hacklar\LogLevel::EMERGENCY,
    ];

    // Get fallback log channel name.
    abstract protected function getFallbackChannelName(): string;

    // Parse the string level into a log level.
    protected function level(dict<string, mixed> $config): \Hacklar\LogLevel {
        $level = $config['level'] ?? 'debug';
        if ($level is string && \HH\Lib\C\contains_key($this->levels, $level))
            return $this->levels[$level];
        throw new \InvalidArgumentException('Invalid log level.');
    }

    // Parse the action level from the given configuration.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function actionLevel(
        dict<string, mixed> $config,
    ): \Hacklar\LogLevel {
        $level = $config['action_level'] ?? 'debug';
        if ($level is string && \HH\Lib\C\contains_key($this->levels, $level))
            return $this->levels[$level];
        throw new \InvalidArgumentException('Invalid log action level.');
    }

    // Extract the log channel from the given configuration.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function parseChannel(dict<string, mixed> $config): string {
        $name = $config['name'] ?? null;
        return $name is string ? $name : $this->getFallbackChannelName();
    }
}
