namespace Hacklar\Test\Laravel\Console\Scheduling;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Console\Application;
use type Illuminate\Console\Scheduling\Event;
use type Illuminate\Container\Container;
use type Illuminate\Support\{ProcessUtils, Str};

/**
 * Port of laravel/framework tests/Console/Scheduling/EventTest.php.
 *
 * Callbacks and filters are closures that receive the event and return
 * awaitables; filtersPass() takes no container. The background command
 * calls schedule:finish through Application::formatCommandString(), so
 * the HHVM binary and artisan.hack replace php_binary() and 'artisan'.
 * The anonymous Event subclass is EventTestCountingEvent, and the
 * EventMutex double is EventTestSequenceMutex. Left out: the Windows
 * cases (HHVM runs on Unix only),
 * testEventCallbackDoesNotInjectIntoUnrelatedTypedParameters (callbacks
 * are not resolved through the container) and
 * testFilterCallbacksMayBeInvokableObjects (Hack has no invokable objects
 * or anonymous classes).
 *
 * Added for this port: testEmailOutputTo and testEmailOutputOnFailure
 * send the captured output through an array-transport Mailer, and
 * testTap.
 *
 * Left out by name:
 * - Windows command building (HHVM runs on Unix only):
 *   testBuildCommandUsingWindows, testBuildCommandInBackgroundUsingWindows.
 */
final class EventTest extends TestCase {
    public function testBuildCommandUsingUnix(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');

        self::assertSame("php -i > '/dev/null' 2>&1", $event->buildCommand());
    }

    public function testBuildCommandInBackgroundUsingUnix(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->runInBackground();

        $scheduleId =
            '"framework/schedule-eeb46c93d45e928d62aaf684d727e213b7094822"';

        self::assertSame(
            "(php -i > '/dev/null' 2>&1 ; ".
            Application::formatCommandString('schedule:finish').
            " {$scheduleId} \"$?\") > '/dev/null' 2>&1 &",
            $event->buildCommand(),
        );
    }

    public function testBuildCommandWithUserUsingUnix(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->user('forge');

        self::assertSame(
            "sudo -u forge -- sh -c 'php -i > '\\''/dev/null'\\'' 2>&1'",
            $event->buildCommand(),
        );
    }

    public function testBuildCommandWithUserAndSpacesInOutputPathUsingUnix(
    ): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->user('forge')->sendOutputTo('/my folder/foo.log');

        self::assertSame(
            "sudo -u forge -- sh -c 'php -i > '\\''/my folder/foo.log'\\'' 2>&1'",
            $event->buildCommand(),
        );
    }

    public function testBuildCommandWithUserAndSingleQuotesInOutputPathUsingUnix(
    ): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->user('forge')->sendOutputTo("/tmp/o'brien.log");

        self::assertSame(
            "sudo -u forge -- sh -c 'php -i > '\\''/tmp/o'\\''\\'\\'''\\''brien.log'\\'' 2>&1'",
            $event->buildCommand(),
        );
    }

    public function testBuildCommandInBackgroundWithUserUsingUnix(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->user('forge')->runInBackground();

        $scheduleId =
            '"framework/schedule-eeb46c93d45e928d62aaf684d727e213b7094822"';

        $background = "(php -i > '/dev/null' 2>&1 ; ".
            Application::formatCommandString('schedule:finish').
            " {$scheduleId} \"$?\") > '/dev/null' 2>&1 &";

        self::assertSame(
            'sudo -u forge -- sh -c '.ProcessUtils::escapeArgument($background),
            $event->buildCommand(),
        );
    }

    public function testBuildCommandSendOutputTo(): void {
        $quote = "'";

        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->sendOutputTo('/dev/null');
        self::assertSame(
            "php -i > {$quote}/dev/null{$quote} 2>&1",
            $event->buildCommand(),
        );

        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->sendOutputTo('/my folder/foo.log');
        self::assertSame(
            "php -i > {$quote}/my folder/foo.log{$quote} 2>&1",
            $event->buildCommand(),
        );
    }

    public function testBuildCommandAppendOutput(): void {
        $quote = "'";

        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->appendOutputTo('/dev/null');
        self::assertSame(
            "php -i >> {$quote}/dev/null{$quote} 2>&1",
            $event->buildCommand(),
        );
    }

    public function testNextRunDate(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->dailyAt('10:15');

        self::assertSame('10:15:00', $event->nextRunDate()->format('H:i:s'));
    }

    public function testCustomMutexName(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->description('Fancy command description');

        self::assertSame(
            'framework/schedule-eeb46c93d45e928d62aaf684d727e213b7094822',
            $event->mutexName(),
        );

        $event->createMutexNameUsing(
            (Event $event) ==> Str::slug($event->description ?? ''),
        );

        self::assertSame('fancy-command-description', $event->mutexName());
    }

    public async function testBeforeAndAfterCallbacksCanReceiveEvent(
    ): Awaitable<void> {
        $container = new Container();
        $beforeEvent = new Ref(null);
        $afterEvent = new Ref(null);
        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->before(async (Event $event) ==> {
            $beforeEvent->value = $event;
        });

        $event->after(async (Event $event) ==> {
            $afterEvent->value = $event;
        });

        await $event->callBeforeCallbacks($container);
        await $event->callAfterCallbacks($container);

        self::assertSame($event, $beforeEvent->value);
        self::assertSame($event, $afterEvent->value);
    }

    public async function testEmailOutputTo(): Awaitable<void> {
        list($container, $transport) = self::mailContainer();
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->description('Nightly report');
        $output =
            \sys_get_temp_dir().'/schedule-email-'.\bin2hex(\random_bytes(4));
        $event->sendOutputTo($output);
        $event->emailOutputTo('taylor@laravel.com');
        $event->emailWrittenOutputTo('dayle@laravel.com');

        \file_put_contents($output, '');
        await $event->callAfterCallbacks($container);
        self::assertSame(0, $transport->messages()->count());

        \file_put_contents($output, 'report body');
        try {
            await $event->callAfterCallbacks($container);
        } finally {
            \unlink($output);
        }
        self::assertSame(2, $transport->messages()->count());
        $sent = ($transport->messages()->first() as nonnull)->toString();
        self::assertStringContainsString('Subject: Nightly report', $sent);
        self::assertStringContainsString('taylor@laravel.com', $sent);
        self::assertStringContainsString('report body', $sent);
    }

    public async function testEmailOutputOnFailure(): Awaitable<void> {
        list($container, $transport) = self::mailContainer();
        $event = new Event(new FakeEventMutex(), 'php -i');
        $output =
            \sys_get_temp_dir().'/schedule-email-'.\bin2hex(\random_bytes(4));
        $event->sendOutputTo($output);
        $event->emailOutputOnFailure('taylor@laravel.com');

        $event->exitCode = 0;
        await $event->callAfterCallbacks($container);
        self::assertSame(0, $transport->messages()->count());

        $event->exitCode = 1;
        await $event->callAfterCallbacks($container);
        self::assertSame(1, $transport->messages()->count());
        self::assertStringContainsString(
            'Subject: Scheduled Job Output For [php -i]',
            ($transport->messages()->first() as nonnull)->toString(),
        );
    }

    public function testTap(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $seen = new Ref(null);
        self::assertSame(
            $event,
            $event->tap($e ==> {
                $seen->value = $e;
            }),
        );
        self::assertSame($event, $seen->value);
    }

    private static function mailContainer(
    ): (Container, \Illuminate\Mail\Transport\ArrayTransport) {
        $transport = new \Illuminate\Mail\Transport\ArrayTransport();
        $mailer = new \Illuminate\Mail\Mailer('array', $transport);
        $mailer->alwaysFrom('scheduler@laravel.com');
        $container = new Container();
        $container->instance<\Illuminate\Contracts\Mail\Mailer>($mailer);
        return tuple($container, $transport);
    }

    public async function testFilterCallbacksCanReceiveEvent(
    ): Awaitable<void> {
        $filterEvent = new Ref(null);
        $rejectEvent = new Ref(null);
        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->when(async (Event $event) ==> {
            $filterEvent->value = $event;

            return true;
        });

        $event->skip(async (Event $event) ==> {
            $rejectEvent->value = $event;

            return false;
        });

        self::assertTrue(await $event->filtersPass());
        self::assertSame($event, $filterEvent->value);
        self::assertSame($event, $rejectEvent->value);
    }

    public async function testEventCallbackResolvesByTypeRegardlessOfParameterName(
    ): Awaitable<void> {
        $container = new Container();
        $beforeEvent = new Ref(null);
        $filterEvent = new Ref(null);
        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->before(async (Event $scheduledEvent) ==> {
            $beforeEvent->value = $scheduledEvent;
        });

        $event->when(async (Event $scheduledEvent) ==> {
            $filterEvent->value = $scheduledEvent;

            return true;
        });

        await $event->callBeforeCallbacks($container);
        self::assertTrue(await $event->filtersPass());

        self::assertSame($event, $beforeEvent->value);
        self::assertSame($event, $filterEvent->value);
    }

    public async function testRunIndicatesWhenSkippedBecauseOverlapping(
    ): Awaitable<void> {
        $container = new Container();
        $beforeCallbackCalled = new Ref(false);
        $event = new EventTestCountingEvent(
            new EventTestSequenceMutex(vec[false]),
            'php -i',
        );

        $event->withoutOverlapping();
        $event->before(async $_ ==> {
            $beforeCallbackCalled->value = true;
        });

        await $event->run($container);

        self::assertTrue($event->skippedBecauseOverlapping);
        self::assertSame(0, $event->executions);
        self::assertFalse($beforeCallbackCalled->value);
    }

    public async function testRunResetsSkippedBecauseOverlapping(
    ): Awaitable<void> {
        $container = new Container();
        $mutex = new EventTestSequenceMutex(vec[false, true]);
        $event = new EventTestCountingEvent($mutex, 'php -i');

        $event->withoutOverlapping();

        await $event->run($container);
        self::assertTrue($event->skippedBecauseOverlapping);

        await $event->run($container);

        self::assertFalse($event->skippedBecauseOverlapping);
        self::assertSame(1, $event->executions);
        self::assertSame(vec[], $mutex->creates);
        self::assertSame(1, $mutex->forgets);
    }

    public function testDaysOfMonthMethod(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');

        $event->daysOfMonth(1, 15);
        self::assertSame('0 0 1,15 * *', $event->getExpression());

        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->daysOfMonth(vec[1, 10, 20, 30]);
        self::assertSame('0 0 1,10,20,30 * *', $event->getExpression());
    }

    public function testEventDoesNotRunWhenPausedByDefault(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');

        self::assertFalse($event->runsWhenPaused());
    }

    public function testEventRunsWhenMarkedAsEvenWhenPaused(): void {
        $event = new Event(new FakeEventMutex(), 'php -i');
        $event->evenWhenPaused();

        self::assertTrue($event->runsWhenPaused());
    }
}

<<__EntryPoint>>
async function laravel_console_scheduling_event_test(): Awaitable<void> {
    await (new EventTest())->run();
}
