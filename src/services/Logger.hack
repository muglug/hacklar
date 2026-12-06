namespace Lara;

use namespace HH\Lib\{C, Dict, Str};

enum LogLevel: string as string {
  DEBUG = 'debug';
  INFO = 'info';
  WARNING = 'warning';
  ERROR = 'error';
}

enum LogFormat: string {
  JSON = 'json';
  TEXT = 'text';
}

type LogChannel = shape(
  'level' => LogLevel,
  'format' => LogFormat,
  'write' => (function(string): void),
);

final class Logger {
  const dict<string, int> PRIORITY =
    dict['debug' => 10, 'info' => 20, 'warning' => 30, 'error' => 40];
  private ?WorkContext $scope = null;
  private vec<LogChannel> $channels;
  public function __construct(
    LogLevel $minimum,
    (function(string): void) $sink,
    private dict<string, mixed> $context = dict[],
  ) {
    $this->channels = vec[
      shape('level' => $minimum, 'format' => LogFormat::JSON, 'write' => $sink),
    ];
  }
  public static function channels(vec<LogChannel> $channels): Logger {
    $first = C\firstx($channels);
    $instance = new Logger($first['level'], $first['write'], dict[]);
    $instance->channels = $channels;
    return $instance;
  }
  public function forContext(WorkContext $context): Logger {
    $next = clone $this;
    $next->scope = $context;
    return $next;
  }
  public function with(dict<string, mixed> $context): Logger {
    $next = clone $this;
    $next->context = Dict\merge($this->context, $context);
    return $next;
  }
  public function log(
    LogLevel $level,
    string $message,
    dict<string, mixed> $fields = dict[],
  ): void {
    $record = shape(
      'time' => \gmdate('c') as string,
      'level' => (string)$level,
      'message' => $message,
      'context' =>
        Dict\merge($this->scope?->fields() ?? dict[], $this->context, $fields),
    );
    foreach ($this->channels as $channel) {
      if (self::PRIORITY[$level] < self::PRIORITY[$channel['level']]) continue;
      $line = $channel['format'] === LogFormat::JSON
        ? \json_encode($record, \JSON_PARTIAL_OUTPUT_ON_ERROR) as string
        : 'time='.
          $record['time'].
          ' level='.
          (string)$level.
          ' message='.
          (\json_encode($message, \JSON_PARTIAL_OUTPUT_ON_ERROR) as string).
          ' context='.
          (
            \json_encode($record['context'], \JSON_PARTIAL_OUTPUT_ON_ERROR)
              as string
          );
      ($channel['write'])($line);
    }
  }
  public static function configured(string $directory): Logger {
    $level = Environment::get('LOG_LEVEL', 'info');
    $format = Environment::get('LOG_FORMAT', 'json');
    $channels = vec[];
    foreach (
      Str\split(Environment::get('LOG_CHANNEL', 'stderr'), ',') as $channel
    ) {
      $name = Str\trim($channel);
      $prefix = 'LOG_'.Str\uppercase($name).'_';
      $output = LogFormat::assert(Environment::get($prefix.'FORMAT', $format));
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
                \mkdir($directory, 0700, true) || \is_dir($directory),
                'Cannot create log directory',
              );
            $path = $directory.'/laravel-'.(\gmdate('Y-m-d') as string).'.log';
            invariant(
              \file_put_contents($path, $line."\n", \FILE_APPEND | \LOCK_EX) ===
                Str\length($line) + 1,
              'Cannot append application log',
            );
          };
          break;
        case 'laravel-cloud-socket':
          $output = LogFormat::JSON;
          $socket = Environment::get(
            'LARAVEL_CLOUD_LOG_SOCKET',
            'unix:///tmp/cloud-init.sock',
          );
          $write = (string $line) ==> {
            try {
              LineSocket::send($socket, $line);
            } catch (\Throwable $failure) {
              \error_log('Cloud log delivery failed: '.$failure->getMessage());
            }
          };
          break;
        default:
          throw new \InvalidArgumentException('Unknown log channel '.$name);
      }
      $channels[] = shape(
        'level' => LogLevel::assert(Environment::get($prefix.'LEVEL', $level)),
        'format' => $output,
        'write' => $write,
      );
    }
    return self::channels($channels);
  }
}
