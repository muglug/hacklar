namespace Illuminate\Contracts\Log;

use type Illuminate\Log\LogRecord;

// Laravel's Illuminate\Contracts\Log\ContextLogProcessor: a Monolog
// processor (ProcessorInterface) that adds the shared context to records.
// Hack cannot call __invoke, so Monolog's __invoke is process().
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface ContextLogProcessor {
    public function process(LogRecord $record): LogRecord;
}
