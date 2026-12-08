namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\Console\Scheduling\{
    FakeApplication,
    FakeEventMutex,
};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Scheduling\Event;

enum ScheduledEventTestEnvironment: string as string {
    Local = 'local';
    Production = 'production';
}

/**
 * Port of laravel/framework tests/Console/ConsoleScheduledEventTest.php.
 *
 * Each event's frozen Hacklar\Clock stands in for Carbon::setTestNow (on
 * a fixed day where Laravel uses today), FakeApplication stands in for
 * the ApplicationContract doubles and the Foundation Application, and
 * filtersPass() takes no application. Hack enum values are their backing
 * strings, so environments() takes the enum constants directly. Nothing
 * is left out.
 */
final class ConsoleScheduledEventTest extends TestCase {
    private string $defaultTimezone = 'UTC';

    <<__Override>>
    protected function setUp(): void {
        $this->defaultTimezone = \date_default_timezone_get();
        \date_default_timezone_set('UTC');
    }

    <<__Override>>
    protected function tearDown(): void {
        \date_default_timezone_set($this->defaultTimezone);
    }

    public async function testBasicCronCompilation(): Awaitable<void> {
        $app = new FakeApplication('production');

        $event = new Event(new FakeEventMutex(), 'php foo');
        self::assertSame('* * * * *', $event->getExpression());
        self::assertTrue(await $event->isDue($app));
        self::assertTrue(await $event->skip(async $_ ==> true)->isDue($app));
        self::assertFalse(await $event->skip(async $_ ==> true)->filtersPass());

        $event = new Event(new FakeEventMutex(), 'php foo');
        self::assertSame('* * * * *', $event->getExpression());
        self::assertFalse(await $event->environments('local')->isDue($app));

        $event = new Event(new FakeEventMutex(), 'php foo');
        self::assertSame('* * * * *', $event->getExpression());
        self::assertFalse(
            await $event->when(async $_ ==> false)->filtersPass(),
        );

        $event = new Event(new FakeEventMutex(), 'php foo');
        self::assertSame('* * * * *', $event->getExpression());
        self::assertFalse(await $event->when(false)->filtersPass());

        // chained rules should be commutative
        $eventA = new Event(new FakeEventMutex(), 'php foo');
        $eventB = new Event(new FakeEventMutex(), 'php foo');
        self::assertEquals(
            $eventA->daily()->hourly()->getExpression(),
            $eventB->hourly()->daily()->getExpression(),
        );

        $eventA = new Event(new FakeEventMutex(), 'php foo');
        $eventB = new Event(new FakeEventMutex(), 'php foo');
        self::assertEquals(
            $eventA->weekdays()->hourly()->getExpression(),
            $eventB->hourly()->weekdays()->getExpression(),
        );

        self::assertSame(3, $app->maintenanceCalls);
        self::assertSame(3, $app->environmentCalls);
    }

    public async function testEventIsDueCheck(): Awaitable<void> {
        $app = new FakeApplication('production');
        // 2015-01-01 00:00:00 UTC.
        $clock = new Clock('UTC', 1420070400);

        $event = new Event(new FakeEventMutex(), 'php foo', null, $clock);
        self::assertSame('* * * * 4', $event->thursdays()->getExpression());
        self::assertTrue(await $event->isDue($app));

        $event = new Event(new FakeEventMutex(), 'php foo', null, $clock);
        self::assertSame(
            '0 19 * * 3',
            $event->wednesdays()->at('19:00')->timezone('EST')->getExpression(),
        );
        self::assertTrue(await $event->isDue($app));

        self::assertSame(2, $app->maintenanceCalls);
        self::assertSame(2, $app->environmentCalls);
    }

    // Today at 09:00 UTC; here 2024-01-08.
    private static function nineAm(): Clock {
        return new Clock('UTC', 1704704400);
    }

    private static function event(Clock $clock): Event {
        return new Event(new FakeEventMutex(), 'php foo', 'UTC', $clock);
    }

    public async function testTimeBetweenChecks(): Awaitable<void> {
        $clock = self::nineAm();

        $event = self::event($clock);
        self::assertTrue(await $event->between('8:00', '10:00')->filtersPass());

        $event = self::event($clock);
        self::assertTrue(await $event->between('9:00', '9:00')->filtersPass());

        $event = self::event($clock);
        self::assertTrue(
            await $event->between('23:00', '10:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertTrue(await $event->between('8:00', '6:00')->filtersPass());

        $event = self::event($clock);
        self::assertFalse(
            await $event->between('10:00', '11:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertFalse(
            await $event->between('10:00', '8:00')->filtersPass(),
        );
    }

    public async function testTimeBetweenChecksTimezoneCallOrder(
    ): Awaitable<void> {
        // 2024-07-01 09:00:00 UTC.
        $clock = new Clock('UTC', 1719824400);

        $event = self::event($clock);
        self::assertTrue(
            await $event->timezone('Europe/Rome')
                ->between('10:00', '12:00')
                ->filtersPass(),
        );

        $event = self::event($clock);
        self::assertTrue(
            await $event->between('10:00', '12:00')
                ->timezone('Europe/Rome')
                ->filtersPass(),
        );

        $event = self::event($clock);
        self::assertFalse(
            await $event->timezone('Europe/Rome')
                ->unlessBetween('10:00', '12:00')
                ->filtersPass(),
        );

        $event = self::event($clock);
        self::assertFalse(
            await $event->unlessBetween('10:00', '12:00')
                ->timezone('Europe/Rome')
                ->filtersPass(),
        );
    }

    public async function testTimeUnlessBetweenChecks(): Awaitable<void> {
        $clock = self::nineAm();

        $event = self::event($clock);
        self::assertFalse(
            await $event->unlessBetween('8:00', '10:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertFalse(
            await $event->unlessBetween('9:00', '9:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertFalse(
            await $event->unlessBetween('23:00', '10:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertFalse(
            await $event->unlessBetween('8:00', '6:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertTrue(
            await $event->unlessBetween('10:00', '11:00')->filtersPass(),
        );

        $event = self::event($clock);
        self::assertTrue(
            await $event->unlessBetween('10:00', '8:00')->filtersPass(),
        );
    }

    public function testEnvironmentsWithEnums(): void {
        $event = new Event(new FakeEventMutex(), 'php foo');

        $event->environments(ScheduledEventTestEnvironment::Production);
        self::assertSame(vec['production'], $event->environments);
        self::assertTrue($event->runsInEnvironment('production'));
        self::assertFalse($event->runsInEnvironment('local'));

        $event->environments(
            vec[ScheduledEventTestEnvironment::Local, 'staging'],
        );
        self::assertSame(vec['local', 'staging'], $event->environments);

        $event->environments(
            ScheduledEventTestEnvironment::Local,
            ScheduledEventTestEnvironment::Production,
        );
        self::assertSame(vec['local', 'production'], $event->environments);
    }
}

<<__EntryPoint>>
async function laravel_console_scheduled_event_test(): Awaitable<void> {
    await (new ConsoleScheduledEventTest())->run();
}
