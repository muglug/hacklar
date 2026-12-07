namespace Laravel\Tracing;

use namespace HH\Lib\SecureRandom;
type TraceFields = dict<string, arraykey>;

final class Span {
    public string $id;
    private int $start;
    private bool $finished = false;
    public function __construct(
        private \Laravel\Tracing\Trace $trace,
        private ?string $parent,
        private string $name,
        private int $kind,
    ) {
        $this->id = \bin2hex(SecureRandom\string(8)) as string;
        $this->start = (int)(\microtime(true) * 1000000) * 1000;
    }
    public function child(string $name, int $kind = 1): \Laravel\Tracing\Span {
        return new \Laravel\Tracing\Span($this->trace, $this->id, $name, $kind);
    }
    public function header(): string {
        return '00-'.
            $this->trace->id.
            '-'.
            $this->id.
            ($this->trace->sampled ? '-01' : '-00');
    }
    public function finish(
        \Laravel\Tracing\TraceFields $fields,
        bool $error,
        ?string $name = null,
    ): void {
        if ($this->finished || !$this->trace->sampled) return;
        $this->finished = true;
        $attrs = vec[];
        foreach ($fields as $key => $value)
            $attrs[] = shape(
                'key' => $key,
                'value' => $value is int
                    ? dict['intValue' => (string)$value]
                    : dict['stringValue' => $value],
            );
        $span = dict[
            'traceId' => $this->trace->id,
            'spanId' => $this->id,
            'name' => $name ?? $this->name,
            'kind' => $this->kind,
            'startTimeUnixNano' => (string)$this->start,
            'endTimeUnixNano' =>
                (string)((int)(\microtime(true) * 1000000) * 1000),
            'attributes' => $attrs,
            'status' => shape('code' => $error ? 2 : 0),
        ];
        $parent = $this->parent;
        if ($parent is nonnull) $span['parentSpanId'] = $parent;
        $this->trace->spans[] = $span;
    }
}
