namespace Illuminate\Log;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\Support\{Arrayable, Jsonable};

// What the level methods accept: Laravel's Arrayable|Jsonable|Stringable|
// array|string. A case type cannot hold more than one interface, so the
// message is checked when it is formatted.
type LogMessage = mixed;

// One message as the channels receive it: Monolog's LogRecord fields.
// Processors may add "extra" fields, which are written when present.
type LogRecord = shape(
    'time' => string,
    'level' => string,
    'message' => string,
    'context' => dict<string, mixed>,
    ?'extra' => dict<string, mixed>,
);

// A Monolog processor: given a record, returns the record to write.
type LogProcessor = (function(LogRecord): LogRecord);

/**
 * Laravel's Illuminate\Log\Logger. Laravel wraps a Monolog logger; here the
 * logger writes to its channels (Hacklar\LogChannel: a minimum level, a
 * format and a writer) itself, and getLogger() returns those channels.
 * pushProcessor() and getProcessors() are the Monolog methods Laravel
 * reaches through __call. Listeners registered with listen() are kept on
 * the logger and run synchronously; when an event dispatcher is set,
 * listen() registers on it and each MessageLogged is dispatched on it,
 * waiting for its listeners because the level methods are not async.
 * The text format writes a Throwable in the context as Monolog's
 * LineFormatter does: "[object] (Class(code: C): message at file:line)".
 */
final class Logger {
    use \Illuminate\Support\Traits\Conditionable;

    // Monolog's severities for the PSR-3 levels.
    const dict<string, int> PRIORITY = dict[
        'debug' => 100,
        'info' => 200,
        'notice' => 250,
        'warning' => 300,
        'error' => 400,
        'critical' => 500,
        'alert' => 550,
        'emergency' => 600,
    ];
    private ?\Illuminate\Log\Context\Repository $scope = null;
    private vec<LogProcessor> $processors = vec[];
    // The event dispatcher instance.
    protected ?\Illuminate\Events\Dispatcher<Events\MessageLogged> $dispatcher =
        null;
    private vec<\Hacklar\LogChannel> $channels;
    // Shared with clones from withContext and forContext.
    private \HH\Lib\Ref<vec<(function(Events\MessageLogged): void)>> $listeners;
    public function __construct(
        \Hacklar\LogLevel $minimum,
        (function(string): void) $sink,
        private dict<string, mixed> $context = dict[],
    ) {
        $this->listeners = new \HH\Lib\Ref(vec[]);
        $this->channels = vec[
            shape(
                'level' => $minimum,
                'format' => \Hacklar\LogFormat::JSON,
                'write' => $sink,
            ),
        ];
    }
    public static function channels(
        vec<\Hacklar\LogChannel> $channels,
    ): \Illuminate\Log\Logger {
        $first = C\firstx($channels);
        $instance = new \Illuminate\Log\Logger(
            $first['level'],
            $first['write'],
            dict[],
        );
        $instance->channels = $channels;
        return $instance;
    }
    public function forContext(
        \Illuminate\Log\Context\Repository $context,
    ): \Illuminate\Log\Logger {
        $next = clone $this;
        $next->scope = $context;
        return $next;
    }
    // Adds context to every later message from this logger, as Laravel does.
    public function withContext(dict<string, mixed> $context = dict[]): this {
        $this->context = Dict\merge($this->context, $context);
        return $this;
    }

    public function withoutContext(?vec<string> $keys = null): this {
        $this->context = $keys is null
            ? dict[]
            : Dict\filter_keys(
                $this->context,
                $key ==> !C\contains($keys, $key),
            );
        return $this;
    }

    public function emergency(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::EMERGENCY, $message, $context);
    }

    public function alert(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::ALERT, $message, $context);
    }

    public function critical(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::CRITICAL, $message, $context);
    }

    public function error(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::ERROR, $message, $context);
    }

    public function warning(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::WARNING, $message, $context);
    }

    public function notice(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::NOTICE, $message, $context);
    }

    public function info(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::INFO, $message, $context);
    }

    public function debug(
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::DEBUG, $message, $context);
    }

    public function write(
        \Hacklar\LogLevel $level,
        LogMessage $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog($level, $message, $context);
    }

    // Messages no channel handles are dropped before they are formatted.
    protected function writeLog(
        \Hacklar\LogLevel $level,
        LogMessage $message,
        dict<string, mixed> $context,
    ): void {
        if (
            !C\any(
                $this->channels,
                $channel ==>
                    self::PRIORITY[$level] >= self::PRIORITY[$channel['level']],
            )
        ) return;
        $message = $this->formatMessage($message);
        $this->log($level, $message, $context);
        $this->fireLogEvent(
            $level,
            $message,
            Dict\merge($this->context, $context),
        );
    }

    // Laravel's formatMessage. Hack's var_export prints vec and dict
    // literals where PHP prints array literals.
    protected function formatMessage(LogMessage $message): string {
        if ($message is vec<_> || $message is dict<_, _>)
            return \var_export($message, true) as string;
        if ($message is Jsonable) return $message->toJson();
        if ($message is Arrayable<_, _>)
            return \var_export($message->toArray(), true) as string;
        if ($message is string) return $message;
        if ($message is \StringishObject) return $message->__toString();
        throw new \InvalidArgumentException(
            'A log message must be a string, an array, Jsonable, Arrayable or Stringable.',
        );
    }

    // Registers a callback for each message written through the level
    // methods or write(). Laravel requires an event dispatcher; listeners
    // here are kept by the logger and run synchronously.
    public function listen(
        (function(Events\MessageLogged): void) $callback,
    ): void {
        $dispatcher = $this->dispatcher;
        if ($dispatcher is nonnull) {
            $dispatcher->listen(async $event ==> {
                $callback($event);
            });
            return;
        }
        $this->listeners->value[] = $callback;
    }

    protected function fireLogEvent(
        \Hacklar\LogLevel $level,
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $event = new Events\MessageLogged($level, $message, $context);
        foreach ($this->listeners->value as $listener)
            $listener($event);
        $dispatcher = $this->dispatcher;
        if ($dispatcher is nonnull)
            \HH\Asio\join($dispatcher->dispatch($event));
    }

    // Get the underlying logger: its channels.
    public function getLogger(): vec<\Hacklar\LogChannel> {
        return $this->channels;
    }

    // Monolog's pushProcessor: run $processor on each record before it
    // is written.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function pushProcessor(LogProcessor $processor): this {
        $this->processors[] = $processor;
        return $this;
    }

    // Monolog's getProcessors.
    public function getProcessors(): vec<LogProcessor> {
        return $this->processors;
    }

    // Get the event dispatcher instance.
    public function getEventDispatcher(
    ): ?\Illuminate\Events\Dispatcher<Events\MessageLogged> {
        return $this->dispatcher;
    }

    // Set the event dispatcher instance.
    public function setEventDispatcher(
        \Illuminate\Events\Dispatcher<Events\MessageLogged> $dispatcher,
    ): void {
        $this->dispatcher = $dispatcher;
    }

    public function log(
        \Hacklar\LogLevel $level,
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $record = shape(
            'time' => \gmdate('c') as string,
            'level' => (string)$level,
            'message' => $message,
            'context' => Dict\merge(
                $this->scope?->all() ?? dict[],
                $this->context,
                $context,
            ),
        );
        foreach ($this->processors as $processor)
            $record = $processor($record);
        $extra = Shapes::idx($record, 'extra') ?? dict[];
        foreach ($this->channels as $channel) {
            if (self::PRIORITY[$level] < self::PRIORITY[$channel['level']])
                continue;
            $line = $channel['format'] === \Hacklar\LogFormat::JSON
                ? (new \Illuminate\Log\Formatters\JsonFormatter())
                    ->format($record)
                : 'time='.
                $record['time'].
                ' level='.
                (string)$level.
                ' message='.
                (
                    \json_encode($message, \JSON_PARTIAL_OUTPUT_ON_ERROR)
                        as string
                ).
                ' context='.
                (
                    \json_encode(
                        self::normalizeForLine($record['context']),
                        \JSON_PARTIAL_OUTPUT_ON_ERROR,
                    ) as string
                ).
                (
                    C\is_empty($extra)
                        ? ''
                        : ' extra='.
                        (
                            \json_encode($extra, \JSON_PARTIAL_OUTPUT_ON_ERROR)
                                as string
                        )
                );
            ($channel['write'])($line);
        }
    }
    // A Throwable in the context as Monolog's LineFormatter writes it,
    // with its previous exceptions; other values are left as they are.
    private static function normalizeForLine(mixed $data): mixed {
        if ($data is \Throwable) {
            $line = '[object] ('.self::throwableLine($data);
            $previous = $data->getPrevious();
            while ($previous is nonnull) {
                $line .= "\n[previous exception] [object] (".
                    self::throwableLine($previous);
                $previous = $previous->getPrevious();
            }
            return $line;
        }
        if ($data is vec<_>)
            return Vec\map($data, $item ==> self::normalizeForLine($item));
        if ($data is dict<_, _>)
            return Dict\map($data, $item ==> self::normalizeForLine($item));
        return $data;
    }

    private static function throwableLine(\Throwable $e): string {
        return \get_class($e).
            '(code: '.
            (string)$e->getCode().
            '): '.
            $e->getMessage().
            ' at '.
            $e->getFile().
            ':'.
            (string)$e->getLine().
            ')';
    }

    public static function configured(
        string $directory,
    ): \Illuminate\Log\Logger {
        $level = \Illuminate\Support\Env::get('LOG_LEVEL', 'info');
        $format = \Illuminate\Support\Env::get('LOG_FORMAT', 'json');
        $channels = vec[];
        foreach (
            Str\split(
                \Illuminate\Support\Env::get('LOG_CHANNEL', 'stderr'),
                ',',
            ) as $channel
        ) {
            $name = Str\trim($channel);
            $prefix = 'LOG_'.Str\uppercase($name).'_';
            $output = \Hacklar\LogFormat::assert(
                \Illuminate\Support\Env::get($prefix.'FORMAT', $format),
            );
            switch ($name) {
                case 'stderr':
                    $write = (string $line) ==> {
                        \error_log($line);
                    };
                    break;
                case 'stdout':
                    $write = (string $line) ==> {
                        \file_put_contents('php://stdout', $line."\n");
                    };
                    break;
                case 'daily':
                    $write = (string $line) ==> {
                        if (!\is_dir($directory))
                            invariant(
                                \mkdir($directory, 0700, true) ||
                                    \is_dir($directory),
                                'Cannot create log directory',
                            );
                        $path = $directory.
                            '/laravel-'.
                            (\gmdate('Y-m-d') as string).
                            '.log';
                        invariant(
                            \file_put_contents(
                                $path,
                                $line."\n",
                                \FILE_APPEND | \LOCK_EX,
                            ) ===
                                Str\length($line) + 1,
                            'Cannot append application log',
                        );
                    };
                    break;
                case 'laravel-cloud-socket':
                    $output = \Hacklar\LogFormat::JSON;
                    $socket = \Illuminate\Support\Env::get(
                        'LARAVEL_CLOUD_LOG_SOCKET',
                        'unix:///tmp/cloud-init.sock',
                    );
                    $write = (string $line) ==> {
                        try {
                            \Hacklar\LineSocket::send($socket, $line);
                        } catch (\Throwable $failure) {
                            \error_log(
                                'Cloud log delivery failed: '.
                                $failure->getMessage(),
                            );
                        }
                    };
                    break;
                default:
                    throw new \InvalidArgumentException(
                        'Unknown log channel '.$name,
                    );
            }
            $channels[] = shape(
                'level' => \Hacklar\LogLevel::assert(
                    \Illuminate\Support\Env::get($prefix.'LEVEL', $level),
                ),
                'format' => $output,
                'write' => $write,
            );
        }
        return self::channels($channels);
    }
}
