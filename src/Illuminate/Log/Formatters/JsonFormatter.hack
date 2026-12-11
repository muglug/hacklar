namespace Illuminate\Log\Formatters;

use namespace HH\Lib\{Dict, Vec};
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Log\LogRecord;

/**
 * Laravel's JsonFormatter: the formatter of a "json" log channel, which
 * writes each record as one JSON line. Laravel's extends Monolog's
 * JsonFormatter, which is not ported; format() writes the record's fields
 * (time, level, message, context and any extra) and normalizes the
 * Throwables in it as Monolog does: class, message, code, file:line, trace
 * and previous. As Laravel's override does, an exception the handler is
 * not reporting right now also carries the handler's context for it
 * (buildContextForException()). Laravel's getExceptionContext() reads an
 * exception's own context() method by name; Hack has no method_exists()
 * dispatch, so exception context comes from the handler's context
 * callbacks.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's formatter is open to subclasses. */
class JsonFormatter {
    // Format a record as one JSON line.
    public function format(LogRecord $record): string {
        $normalized = dict[
            'time' => $record['time'],
            'level' => $record['level'],
            'message' => $record['message'],
            'context' => $this->normalize($record['context']),
        ];
        $extra = Shapes::idx($record, 'extra');
        if ($extra is nonnull) $normalized['extra'] = $this->normalize($extra);
        return \json_encode($normalized, \JSON_PARTIAL_OUTPUT_ON_ERROR)
            as string;
    }

    // Normalize a context value: Throwables become arrays, recursively.
    protected function normalize(mixed $data, int $depth = 0): mixed {
        if ($depth > 9) return 'Over 9 levels deep, aborting normalization';
        if ($data is \Throwable)
            return $this->normalizeException($data, $depth);
        if ($data is vec<_>)
            return
                Vec\map($data, $item ==> $this->normalize($item, $depth + 1));
        if ($data is dict<_, _>)
            return
                Dict\map($data, $item ==> $this->normalize($item, $depth + 1));
        return $data;
    }

    // Normalize an exception as Monolog does, with the exception handler's
    // context for an exception it is not reporting.
    protected function normalizeException(
        \Throwable $e,
        int $depth = 0,
    ): dict<string, mixed> {
        $response = dict[
            'class' => \get_class($e),
            'message' => $e->getMessage(),
            'code' => $e->getCode(),
            'file' => $e->getFile().':'.$e->getLine(),
            'trace' => Vec\filter_nulls(Vec\map(
                $e->getTrace(),
                $frame ==> {
                    if (!($frame is KeyedContainer<_, _>)) return null;
                    $file = $frame['file'] ?? null;
                    $line = $frame['line'] ?? null;
                    return $file is string && $line is int
                        ? $file.':'.$line
                        : null;
                },
            )),
        ];
        $previous = $e->getPrevious();
        if ($previous is nonnull)
            $response['previous'] =
                $this->normalizeException($previous, $depth + 1);

        $container = Container::getInstance();
        if (!$container->bound<Handler>())
            return
                Dict\merge($this->getExceptionContext($e, $depth), $response);
        $handler = $container->make<Handler>();
        if (!$handler->isReporting($e)) {
            $context = $this->normalize(
                $handler->buildContextForException($e),
                $depth + 1,
            );
            if ($context is dict<_, _>) {
                $merged = dict[];
                foreach ($context as $key => $value)
                    if ($key is string) $merged[$key] = $value;
                $response = Dict\merge($merged, $response);
            }
        }
        return $response;
    }

    // The exception's own context: none without a handler, since Hack has
    // no context() method found by name.
    protected function getExceptionContext(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        \Throwable $e,
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        int $depth,
    ): dict<string, mixed> {
        return dict[];
    }
}
