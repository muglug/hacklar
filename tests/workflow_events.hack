namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str};

final class WorkflowEventObservations {
    public vec<string> $seen = vec[];
    public vec<string> $messages = vec[];
}

<<__EntryPoint>>
async function workflow_events_test(): Awaitable<void> {
    $observations = new WorkflowEventObservations();
    $context = new \Illuminate\Log\Context\Repository();
    $context->add('tenant', 'north');
    $context->addHidden('internal', 'hidden tenant detail');
    $run = new \Laravel\Workflow\WorkflowRunInfo(
        'run-9',
        'users.onboard',
        2,
        $context,
    );
    $events = new \Laravel\Workflow\WorkflowEvents(new \Illuminate\Log\Logger(
        Hacklar\LogLevel::ERROR,
        $line ==> {
            $observations->messages[] = $line;
            throw new \RuntimeException('Logger unavailable');
        },
    ));
    $events->completed()->listen(async $_event ==> {
        $observations->seen[] = 'first completed listener';
        throw new \RuntimeException('Listener unavailable');
    });
    $events->completed()->listen(async $event ==> {
        invariant(
            $event->run->id === $run->id &&
                $event->run->name === $run->name &&
                $event->run->generation === $run->generation &&
                $event->output === 'ready' &&
                $event->run->context->get('tenant') === 'north' &&
                $event->run->context->getHidden('internal') ===
                    'hidden tenant detail',
            'Completion carries the original run and context',
        );
        $observations->seen[] = 'second completed listener';
    });
    $failure = new \RuntimeException('Workflow failed');
    $events->failed()->listen(async $event ==> {
        invariant(
            $event->run->id === $run->id && $event->error === $failure,
            'Failure cause',
        );
        $observations->seen[] = 'failed listener';
    });
    $events->cancelled()->listen(async $event ==> {
        invariant(
            $event->run->id === $run->id && $event->reason === 'tenant closed',
            'Cancellation reason',
        );
        $observations->seen[] = 'cancelled listener';
    });
    await $events->publishCompleted($run, 'ready');
    await $events->publishFailed($run, $failure);
    await $events->publishCancelled($run, 'tenant closed');
    invariant(
        $observations->seen ===
            vec[
                'first completed listener',
                'second completed listener',
                'failed listener',
                'cancelled listener',
            ],
        'The failing listener and logger do not interrupt lifecycle dispatch',
    );
    $line = $observations->messages[0] ?? '';
    invariant(
        C\count($observations->messages) === 1 &&
            Str\contains($line, '"tenant":"north"') &&
            Str\contains($line, '"run_id":"run-9"') &&
            Str\contains($line, '"generation":2') &&
            Str\contains($line, '"event":"completed"') &&
            !Str\contains($line, 'hidden tenant detail'),
        'Listener failure logging keeps visible context and run identity',
    );
}
