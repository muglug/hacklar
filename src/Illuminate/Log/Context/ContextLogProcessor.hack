namespace Illuminate\Log\Context;

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Log\ContextLogProcessor as ContextLogProcessorContract
;
use type Illuminate\Log\LogRecord;

/**
 * Laravel's Illuminate\Log\Context\ContextLogProcessor: adds the visible
 * context of the global container's Repository, values and stacks, to a
 * record's "extra" fields. Hack cannot call __invoke, so Laravel's __invoke is process(),
 * and LogManager pushes $record ==> $processor->process($record) onto
 * each logger.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's processor may be extended. */
class ContextLogProcessor implements ContextLogProcessorContract {
    // Add contextual data to the log's "extra" parameter.
    public function process(LogRecord $record): LogRecord {
        $app = Container::getInstance();
        if (!$app->bound<Repository>()) return $record;
        $record['extra'] = \HH\Lib\Dict\merge(
            Shapes::idx($record, 'extra') ?? dict[],
            $app->get<Repository>()->all(),
            $app->get<Repository>()->allStacks(),
        );
        return $record;
    }
}
