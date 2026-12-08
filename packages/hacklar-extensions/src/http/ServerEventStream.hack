namespace Hacklar;

use namespace HH\Lib\{C, IO};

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
