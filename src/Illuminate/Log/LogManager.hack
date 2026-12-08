namespace Illuminate\Log;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Config\Repository as Config;
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Log\ContextLogProcessor;

// A channel's configuration: an item of logging.channels.
type LogChannelConfig = dict<string, mixed>;

// A custom driver creator, given the container and the channel config.
type LogDriverCreator = (function(Container, LogChannelConfig): Logger);

/**
 * Laravel's Illuminate\Log\LogManager, reading the "logging" item of the
 * bound config Repository. A channel is an Illuminate\Log\Logger whose
 * channels (Hacklar\LogChannel) stand in for Monolog's handlers:
 *
 * - single, daily, monthly, stack, errorlog and syslog drivers are
 *   ported. daily and monthly name their files as RotatingFileHandler
 *   does and delete the oldest beyond max_files (days for daily).
 * - The monolog driver supports the handlers this port can write to:
 *   StreamHandler (with.stream or handler_with.stream), NullHandler and
 *   SocketHandler (with.connectionString), named by their Monolog class or
 *   short name. Its processors are not supported.
 * - A formatter of "json" or a JsonFormatter class writes JSON lines;
 *   otherwise lines are text.
 * - Left out: the custom driver's "via" factory and "tap" classes (they
 *   construct classes by name; extend() registers a creator instead), the
 *   slack driver, action_level (FingersCrossedHandler), the
 *   replace_placeholders processor and Macroable forwarding through
 *   __call.
 *
 * The level methods forward to the default channel, as Laravel's do.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's manager may be extended. */
class LogManager {
    use ParsesLogConfiguration;

    // The array of resolved channels.
    protected dict<string, Logger> $channels = dict[];

    // The context shared across channels and stacks.
    protected dict<string, mixed> $sharedContext = dict[];

    // The registered custom driver creators.
    protected dict<string, LogDriverCreator> $customCreators = dict[];

    // Create a new Log manager instance.
    public function __construct(protected Container $app) {}

    // Build an on-demand log channel.
    public function build(LogChannelConfig $config): Logger {
        unset($this->channels['ondemand']);
        return $this->get('ondemand', $config);
    }

    // Create a new, on-demand aggregate logger instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function stack(
        vec<string> $channels,
        ?string $channel = null,
    ): Logger {
        $config = dict['channels' => $channels];
        if ($channel is nonnull) $config['name'] = $channel;
        return $this->createStackDriver($config)
            ->withContext($this->sharedContext);
    }

    // Get a log channel instance.
    public function channel(?string $channel = null): Logger {
        return $this->driver($channel);
    }

    // Get a log driver instance.
    public function driver(?string $driver = null): Logger {
        return $this->get($this->parseDriver($driver));
    }

    // Attempt to get the log from the local cache.
    protected function get(
        string $name,
        ?LogChannelConfig $config = null,
    ): Logger {
        $cached = $this->channels[$name] ?? null;
        if ($cached is nonnull) return $cached;
        try {
            $logger = $this->resolve($name, $config)
                ->withContext($this->sharedContext);
        } catch (\Throwable $e) {
            $logger = $this->createEmergencyLogger();
            $logger->emergency(
                'Unable to create configured logger. Using emergency logger.',
                dict['exception' => $e->getMessage()],
            );
            return $logger;
        }
        if ($this->app->bound<ContextLogProcessor>()) {
            $processor = $this->app->get<ContextLogProcessor>();
            $logger->pushProcessor($record ==> $processor->process($record));
        }
        $this->channels[$name] = $logger;
        return $logger;
    }

    // Create an emergency log handler to avoid white screens of death.
    protected function createEmergencyLogger(): Logger {
        $config = $this->configurationFor('emergency') ?? dict[];
        $path = $config['path'] ?? null;
        return Logger::channels(vec[
            $this->channelFor(
                dict['level' => 'debug'],
                $this->fileWriter(
                    $path is string
                        ? $path
                        : \getcwd().'/storage/logs/laravel.log',
                    null,
                    false,
                ),
            ),
        ]);
    }

    // Resolve the given log instance by name.
    protected function resolve(
        string $name,
        ?LogChannelConfig $config = null,
    ): Logger {
        $config ??= $this->configurationFor($name);
        if ($config is null)
            throw new \InvalidArgumentException(
                'Log ['.$name.'] is not defined.',
            );
        $driver = (string)($config['driver'] ?? '');
        if (C\contains_key($this->customCreators, $driver))
            return $this->callCustomCreator($config);
        switch ($driver) {
            case 'stack':
                return $this->createStackDriver($config);
            case 'single':
                return $this->createSingleDriver($config);
            case 'daily':
                return $this->createDailyDriver($config);
            case 'monthly':
                return $this->createMonthlyDriver($config);
            case 'syslog':
                return $this->createSyslogDriver($config);
            case 'errorlog':
                return $this->createErrorlogDriver($config);
            case 'monolog':
                return $this->createMonologDriver($config);
            default:
                throw new \InvalidArgumentException(
                    'Driver ['.$driver.'] is not supported.',
                );
        }
    }

    // Call a custom driver creator.
    protected function callCustomCreator(LogChannelConfig $config): Logger {
        return $this->customCreators[(string)($config['driver'] ?? '')](
            $this->app,
            $config,
        );
    }

    // Create an aggregate log driver instance.
    protected function createStackDriver(LogChannelConfig $config): Logger {
        $names = $config['channels'] ?? vec[];
        if ($names is string) $names = Str\split($names, ',');
        $channels = vec[];
        $processors = vec[];
        if ($names is Traversable<_>) {
            foreach ($names as $name) {
                $logger = $this->channel(Str\trim((string)$name));
                $channels = Vec\concat($channels, $logger->getLogger());
                $processors = Vec\concat($processors, $logger->getProcessors());
            }
        }
        if (($config['ignore_exceptions'] ?? false) === true)
            $channels = Vec\map(
                $channels,
                $channel ==> {
                    $write = $channel['write'];
                    $channel['write'] = (string $line) ==> {
                        try {
                            $write($line);
                        } catch (\Throwable $_) {
                        }
                    };
                    return $channel;
                },
            );
        if (C\is_empty($channels))
            return Logger::channels(vec[$this->nullChannel()]);
        $logger = Logger::channels($channels);
        foreach ($processors as $processor)
            $logger->pushProcessor($processor);
        return $logger;
    }

    // Create an instance of the single file log driver.
    protected function createSingleDriver(LogChannelConfig $config): Logger {
        return Logger::channels(vec[
            $this->channelFor(
                $config,
                $this->fileWriter(
                    (string)($config['path'] ?? ''),
                    self::permission($config),
                    ($config['locking'] ?? false) === true,
                ),
            ),
        ]);
    }

    // Create an instance of the daily file log driver.
    protected function createDailyDriver(LogChannelConfig $config): Logger {
        return $this->createRotatingDriver(
            $config,
            'Y-m-d',
            (int)($config['max_files'] ?? $config['days'] ?? 7),
        );
    }

    // Create an instance of the monthly file log driver.
    protected function createMonthlyDriver(LogChannelConfig $config): Logger {
        return $this->createRotatingDriver(
            $config,
            'Y-m',
            (int)($config['max_files'] ?? 3),
        );
    }

    // Create an instance of a rotating file log driver: one file per
    // period, named path-DATE.ext, keeping at most $maxFiles (0 keeps all).
    protected function createRotatingDriver(
        LogChannelConfig $config,
        string $dateFormat,
        int $maxFiles,
    ): Logger {
        $path = (string)($config['path'] ?? '');
        $permission = self::permission($config);
        $locking = ($config['locking'] ?? false) === true;
        $extension = \pathinfo($path, \PATHINFO_EXTENSION) as string;
        $base =
            $extension === '' ? $path : Str\strip_suffix($path, '.'.$extension);
        $suffix = $extension === '' ? '' : '.'.$extension;
        $current = new \HH\Lib\Ref('');
        return Logger::channels(vec[
            $this->channelFor(
                $config,
                (string $line) ==> {
                    $file = $base.'-'.\date($dateFormat).$suffix;
                    $this->fileWriter($file, $permission, $locking)($line);
                    if ($current->value === $file) return;
                    $current->value = $file;
                    if ($maxFiles <= 0) return;
                    $files = \glob($base.'-*'.$suffix);
                    if (!($files is Traversable<_>)) return;
                    $files = Vec\sort(Vec\map($files, $one ==> (string)$one));
                    foreach (
                        Vec\take($files, C\count($files) - $maxFiles) as $old
                    ) {
                        if (\is_writable($old)) \unlink($old);
                    }
                },
            ),
        ]);
    }

    // Create an instance of the syslog log driver.
    protected function createSyslogDriver(LogChannelConfig $config): Logger {
        $name = $this->app->bound<Config>()
            ? $this->app->get<Config>()->get('app.name')
            : null;
        $ident = \Illuminate\Support\Str::snake(
            $name is string ? $name : 'laravel',
            '-',
        );
        $facility = (int)($config['facility'] ?? \LOG_USER);
        $level = $this->level($config);
        return Logger::channels(vec[
            $this->channelFor(
                $config,
                (string $line) ==> {
                    \openlog($ident, \LOG_PID, $facility);
                    \syslog(self::syslogPriority($level), $line);
                },
            ),
        ]);
    }

    // Create an instance of the "error log" log driver.
    protected function createErrorlogDriver(LogChannelConfig $config): Logger {
        return Logger::channels(vec[
            $this->channelFor(
                $config,
                (string $line) ==> {
                    \error_log($line);
                },
            ),
        ]);
    }

    // Create an instance of any handler available in Monolog that this
    // port can write to.
    protected function createMonologDriver(LogChannelConfig $config): Logger {
        $handler = (string)($config['handler'] ?? '');
        $with = Dict\merge(
            self::dict($config['with'] ?? null),
            self::dict($config['handler_with'] ?? null),
        );
        switch (Str\strip_prefix($handler, 'Monolog\\Handler\\')) {
            case 'StreamHandler':
                $stream = (string)($with['stream'] ?? 'php://stderr');
                if ($stream === 'php://stderr')
                    $write = (string $line) ==> {
                        \file_put_contents('php://stderr', $line."\n");
                    };
                else
                    $write = $this->fileWriter(
                        $stream,
                        self::permission($with),
                        ($with['useLocking'] ?? false) === true,
                    );
                return
                    Logger::channels(vec[$this->channelFor($config, $write)]);
            case 'NullHandler':
                return Logger::channels(vec[$this->nullChannel()]);
            case 'SocketHandler':
                $socket = (string)($with['connectionString'] ?? '');
                return Logger::channels(vec[
                    $this->channelFor(
                        $config,
                        (string $line) ==> {
                            \Hacklar\LineSocket::send($socket, $line);
                        },
                    ),
                ]);
            default:
                throw new \InvalidArgumentException(
                    $handler.
                    ' must be an instance of Monolog\\Handler\\HandlerInterface',
                );
        }
    }

    // A channel at the config's level and format.
    private function channelFor(
        LogChannelConfig $config,
        (function(string): void) $write,
    ): \Hacklar\LogChannel {
        $formatter = $config['formatter'] ?? null;
        $json = $formatter is string &&
            (
                $formatter === 'json' ||
                Str\ends_with($formatter, 'JsonFormatter')
            );
        return shape(
            'level' => $this->level($config),
            'format' =>
                $json ? \Hacklar\LogFormat::JSON : \Hacklar\LogFormat::TEXT,
            'write' => $write,
        );
    }

    // A channel that discards every message.
    private function nullChannel(): \Hacklar\LogChannel {
        return shape(
            'level' => \Hacklar\LogLevel::EMERGENCY,
            'format' => \Hacklar\LogFormat::TEXT,
            'write' => (string $_line) ==> {},
        );
    }

    // A writer appending lines to $path, as Monolog's StreamHandler does:
    // the directory is created on first write, and a new file gets the
    // configured permission.
    private function fileWriter(
        string $path,
        ?int $permission,
        bool $locking,
    ): (function(string): void) {
        return (string $line) ==> {
            if ($path === '')
                throw new \LogicException(
                    'Missing stream url, the stream can not be opened.',
                );
            $directory = \dirname($path);
            if (!\is_dir($directory))
                invariant(
                    \mkdir($directory, 0777, true) || \is_dir($directory),
                    'There is no existing directory at "%s" and it could not be created.',
                    $directory,
                );
            $exists = \is_file($path);
            $written = \file_put_contents(
                $path,
                $line."\n",
                $locking ? \FILE_APPEND | \LOCK_EX : \FILE_APPEND,
            );
            if ($written === false)
                throw new \UnexpectedValueException(
                    'The stream or file "'.$path.'" could not be opened.',
                );
            if (!$exists && $permission is nonnull) \chmod($path, $permission);
        };
    }

    private static function permission(LogChannelConfig $config): ?int {
        $permission =
            $config['permission'] ?? $config['filePermission'] ?? null;
        return $permission is int ? $permission : null;
    }

    private static function syslogPriority(\Hacklar\LogLevel $level): int {
        switch ($level) {
            case \Hacklar\LogLevel::DEBUG:
                return \LOG_DEBUG;
            case \Hacklar\LogLevel::INFO:
                return \LOG_INFO;
            case \Hacklar\LogLevel::NOTICE:
                return \LOG_NOTICE;
            case \Hacklar\LogLevel::WARNING:
                return \LOG_WARNING;
            case \Hacklar\LogLevel::ERROR:
                return \LOG_ERR;
            case \Hacklar\LogLevel::CRITICAL:
                return \LOG_CRIT;
            case \Hacklar\LogLevel::ALERT:
                return \LOG_ALERT;
            case \Hacklar\LogLevel::EMERGENCY:
                return \LOG_EMERG;
        }
    }

    // Config is untyped: a keyed container's string keys, as a dict.
    private static function dict(mixed $value): dict<string, mixed> {
        $result = dict[];
        if (!($value is KeyedContainer<_, _>)) return $result;
        foreach ($value as $key => $item) {
            if ($key is string) $result[$key] = $item;
        }
        return $result;
    }

    // Share context across channels and stacks.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function shareContext(dict<string, mixed> $context): this {
        foreach ($this->channels as $channel)
            $channel->withContext($context);
        $this->sharedContext = Dict\merge($this->sharedContext, $context);
        return $this;
    }

    // The context shared across channels and stacks.
    public function sharedContext(): dict<string, mixed> {
        return $this->sharedContext;
    }

    // Flush the log context on all currently resolved channels.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutContext(?vec<string> $keys = null): this {
        foreach ($this->channels as $channel)
            $channel->withoutContext($keys);
        return $this;
    }

    // Flush the shared context.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function flushSharedContext(): this {
        $this->sharedContext = dict[];
        return $this;
    }

    // Get fallback log channel name.
    <<__Override>>
    protected function getFallbackChannelName(): string {
        $env = $this->app->bound<Config>()
            ? $this->app->get<Config>()->get('app.env')
            : null;
        return $env is string ? $env : 'production';
    }

    // Get the log connection configuration.
    protected function configurationFor(string $name): ?LogChannelConfig {
        if (!$this->app->bound<Config>()) return null;
        $config = $this->app->get<Config>()->get('logging.channels.'.$name);
        return $config is KeyedContainer<_, _> ? self::dict($config) : null;
    }

    // Get the default log driver name.
    public function getDefaultDriver(): ?string {
        if (!$this->app->bound<Config>()) return null;
        $default = $this->app->get<Config>()->get('logging.default');
        return $default is string ? $default : null;
    }

    // Set the default log driver name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDefaultDriver(string $name): void {
        if (!$this->app->bound<Config>())
            $this->app->instance<Config>(new Config());
        $this->app->get<Config>()->set('logging.default', $name);
    }

    // Register a custom driver creator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function extend(string $driver, LogDriverCreator $callback): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }

    // Unset the given channel instance.
    public function forgetChannel(?string $driver = null): void {
        unset($this->channels[$this->parseDriver($driver)]);
    }

    // Parse the driver name: the default when none is given, else "null".
    protected function parseDriver(?string $driver): string {
        $driver ??= $this->getDefaultDriver();
        return Str\trim($driver ?? 'null');
    }

    // Get all of the resolved log channels.
    public function getChannels(): dict<string, Logger> {
        return $this->channels;
    }

    // System is unusable.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function emergency(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->emergency($message, $context);
    }

    // Action must be taken immediately.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function alert(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->alert($message, $context);
    }

    // Critical conditions.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function critical(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->critical($message, $context);
    }

    // Runtime errors that do not require immediate action.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function error(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->error($message, $context);
    }

    // Exceptional occurrences that are not errors.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function warning(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->warning($message, $context);
    }

    // Normal but significant events.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function notice(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->notice($message, $context);
    }

    // Interesting events.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function info(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->info($message, $context);
    }

    // Detailed debug information.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function debug(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->debug($message, $context);
    }

    // Logs with an arbitrary level.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function log(
        \Hacklar\LogLevel $level,
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->driver()->write($level, $message, $context);
    }

    // Set the application instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setApplication(Container $app): this {
        $this->app = $app;
        return $this;
    }
}
