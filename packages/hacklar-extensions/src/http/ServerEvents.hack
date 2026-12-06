namespace Hacklar;

use namespace HH\Lib\{C, IO, Str};
type ServerEvent = shape('event' => string, 'data' => string, 'id' => string);

// Incremental EventSource framing. The last event ID survives dispatches.
final class ServerEvents {
    private string $pending = '';
    private bool $afterCr = false;
    private bool $first = true;
    private string $name = '';
    private string $id = '';
    private vec<string> $data = vec[];
    private int $size = 0;

    public function __construct(
        private (function(\Hacklar\ServerEvent): void) $onEvent,
        private int $limit = 1048576,
    ) {
        invariant($limit > 0, 'Invalid event size limit');
    }
    public static function read(
        IO\ReadHandle $source,
    ): \Hacklar\ServerEventStream {
        return new \Hacklar\ServerEventStream($source);
    }
    public function feed(string $bytes): void {
        $offset = 0;
        $length = Str\length($bytes);
        while ($offset < $length) {
            if ($this->afterCr && $bytes[$offset] === "\n") $offset++;
            $this->afterCr = false;
            if ($offset >= $length) break;
            $n = \strcspn($bytes, "\r\n", $offset) as int;
            invariant(
                $this->size + Str\length($this->pending) + $n <= $this->limit,
                'Event exceeds size limit',
            );
            $this->pending .= Str\slice($bytes, $offset, $n);
            $offset += $n;
            if ($offset === $length) break;
            $this->afterCr = $bytes[$offset] === "\r";
            $offset++;
            $line = $this->pending;
            $this->pending = '';
            if ($this->first) {
                $line = Str\strip_prefix($line, "\xef\xbb\xbf");
                $this->first = false;
            }
            if ($line === '') {
                if ($this->data !== vec[])
                    ($this->onEvent)(shape(
                        'event' => $this->name === '' ? 'message' : $this->name,
                        'id' => $this->id,
                        'data' => Str\join($this->data, "\n"),
                    ));
                $this->name = '';
                $this->data = vec[];
                $this->size = 0;
                continue;
            }
            $field = Str\split($line, ':', 2);
            $value = Str\strip_prefix($field[1] ?? '', ' ');
            switch ($field[0]) {
                case 'data':
                    $this->data[] = $value;
                    $this->size += Str\length($value) + 1;
                    break;
                case 'event':
                    $this->name = $value;
                    break;
                case 'id':
                    if (!Str\contains($value, "\0")) $this->id = $value;
                    break;
                default:
                    break;
            }
        }
    }
}

final class ServerEventStream {
    private \Hacklar\ServerEvents $parser;
    private vec<\Hacklar\ServerEvent> $batch = vec[];
    private int $offset = 0;

    public function __construct(private IO\ReadHandle $source) {
        $this->parser = new \Hacklar\ServerEvents((
            \Hacklar\ServerEvent $event,
        ) ==> {
            $this->batch[] = $event;
        });
    }

    public async function next(): Awaitable<?\Hacklar\ServerEvent> {
        while ($this->offset >= C\count($this->batch)) {
            $this->batch = vec[];
            $this->offset = 0;
            $chunk = await $this->source->readAllowPartialSuccessAsync(65536);
            if ($chunk === '') return null;
            $this->parser->feed($chunk);
        }
        $event = $this->batch[$this->offset];
        $this->offset++;
        return $event;
    }
}
