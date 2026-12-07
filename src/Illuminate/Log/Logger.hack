namespace Illuminate\Log;

use namespace HH\Lib\{C, Dict, Str};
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
    public function withContext(
        dict<string, mixed> $context,
    ): \Illuminate\Log\Logger {
        $next = clone $this;
        $next->context = Dict\merge($this->context, $context);
        return $next;
    }
    public function withoutContext(
        ?vec<string> $keys = null,
    ): \Illuminate\Log\Logger {
        $next = clone $this;
        $next->context = $keys is null
            ? dict[]
            : Dict\filter_keys(
                $this->context,
                $key ==> !C\contains($keys, $key),
            );
        return $next;
    }

    public function emergency(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::EMERGENCY, $message, $context);
    }

    public function alert(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::ALERT, $message, $context);
    }

    public function critical(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::CRITICAL, $message, $context);
    }

    public function error(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::ERROR, $message, $context);
    }

    public function warning(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::WARNING, $message, $context);
    }

    public function notice(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::NOTICE, $message, $context);
    }

    public function info(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::INFO, $message, $context);
    }

    public function debug(
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog(\Hacklar\LogLevel::DEBUG, $message, $context);
    }

    public function write(
        \Hacklar\LogLevel $level,
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        $this->writeLog($level, $message, $context);
    }

    protected function writeLog(
        \Hacklar\LogLevel $level,
        string $message,
        dict<string, mixed> $context,
    ): void {
        if (
            !C\any(
                $this->channels,
                $channel ==>
                    self::PRIORITY[$level] >= self::PRIORITY[$channel['level']],
            )
        ) return;
        $this->log($level, $message, $context);
        $this->fireLogEvent(
            $level,
            $message,
            Dict\merge($this->context, $context),
        );
    }

    // Registers a callback for each message written through the level
    // methods or write(). Laravel requires an event dispatcher; listeners
    // here are kept by the logger and run synchronously.
    public function listen(
        (function(Events\MessageLogged): void) $callback,
    ): void {
        $this->listeners->value[] = $callback;
    }

    protected function fireLogEvent(
        \Hacklar\LogLevel $level,
        string $message,
        dict<string, mixed> $context = dict[],
    ): void {
        foreach ($this->listeners->value as $listener)
            $listener(new Events\MessageLogged($level, $message, $context));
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
                $this->scope?->fields() ?? dict[],
                $this->context,
                $context,
            ),
        );
        foreach ($this->channels as $channel) {
            if (self::PRIORITY[$level] < self::PRIORITY[$channel['level']])
                continue;
            $line = $channel['format'] === \Hacklar\LogFormat::JSON
                ? \json_encode($record, \JSON_PARTIAL_OUTPUT_ON_ERROR) as string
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
                        $record['context'],
                        \JSON_PARTIAL_OUTPUT_ON_ERROR,
                    ) as string
                );
            ($channel['write'])($line);
        }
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
