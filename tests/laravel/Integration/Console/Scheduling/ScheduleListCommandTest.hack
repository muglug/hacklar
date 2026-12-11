namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\Console\Scheduling\{
    FakeEventMutex,
    FakeSchedulingMutex,
};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Console\Scheduling\{
    EventMutex,
    Schedule,
    ScheduleListCommand,
    SchedulingMutex,
};
use type Illuminate\Container\Container;

/**
 * Port of cases from laravel/framework
 * tests/Integration/Console/Scheduling/ScheduleListCommandTest.php: the
 * timezone cases, which cover CronExpressionTimezoneConverter, and the
 * listing cases that schedule commands by name. Commands are scheduled by
 * name rather than command class, and the Artisan script is artisan.hack,
 * so listed command lines read "php artisan.hack".
 *
 * Hack differences:
 * - The schedule takes its own container, with the mutex doubles and a
 *   frozen Hacklar\Clock standing in for Carbon::setTestNow; the command
 *   runs on a console application with a scripted output, which stands in
 *   for withoutMockingConsoleOutput() and Artisan::output().
 * - Event timezones are names, so the DateTimeZone event of
 *   testDisplayScheduleAsJsonUsesTheEventsOwnExpressionAndTimezone uses
 *   the name.
 *
 * Left out:
 * - The listing cases that schedule Laravel command classes, job classes
 *   and invokable classes by name or show their descriptions and closure
 *   locations (testDisplaySchedule, testDisplayScheduleWithSort,
 *   testDisplayScheduleAsJson, testDisplayScheduleAsJsonInVerboseMode,
 *   testDisplayScheduleInVerboseMode and their group siblings).
 * - testDisplayScheduleWithMultipleEnvironmentFilterAsJson: --environment
 *   takes one value.
 * - testClosureCommandsMayBeScheduled: closure commands registered on the
 *   Artisan facade are not scheduled from it.
 * - testDisplayScheduleAsJsonUsesTheScheduleTimezone,
 *   testDisplayScheduleAsJsonIgnoresTheAppTimezoneForEventsWithTheirOwnTimezone:
 *   there is no app.schedule_timezone or app.timezone configuration; the
 *   command takes its default timezone in its constructor.
 * - The "last day of month needing shift" conversion case ('0 8 L * *'):
 *   HackCompat\Cron\CronExpression does not support L, so the due date
 *   cannot be computed.
 */
final class ScheduleListCommandTest extends TestCase {
    private Schedule $schedule;

    public function __construct() {
        $this->schedule = self::newSchedule('2023-01-01 00:00:00');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->setTestNow('2023-01-01 00:00:00');
        ScheduleListCommand::resolveTerminalWidthUsing(() ==> 80);
    }

    // Carbon::setTestNow(): a new schedule over a container whose clock is
    // frozen at the given UTC time.
    private function setTestNow(string $now): void {
        $this->schedule = self::newSchedule($now);
    }

    private static function newSchedule(string $now): Schedule {
        $container = new Container();
        $container->instance<EventMutex>(new FakeEventMutex());
        $container->instance<SchedulingMutex>(new FakeSchedulingMutex());
        $container->instance<Clock>(
            new Clock(
                'UTC',
                (new \DateTimeImmutable($now.' UTC'))->getTimestamp(),
            ),
        );
        return new Schedule(null, $container);
    }

    private async function artisan(vec<string> $arguments): Awaitable<string> {
        $console = new Artisan();
        (new ScheduleListCommand($this->schedule))->register($console);
        $output = new MemoryHandle();
        $status = await $console->run(
            Vec\concat(vec['schedule:list'], $arguments),
            OutputStyle::scripted(
                new MemoryHandle(),
                $output,
                new MemoryHandle(),
                false,
            ),
        );
        self::assertSame(0, $status);
        return $output->getBuffer();
    }

    private async function json(
        vec<string> $arguments = vec[],
    ): Awaitable<vec<dict<string, mixed>>> {
        $decoded = \json_decode(
            await $this->artisan(Vec\concat(vec['--json'], $arguments)),
            true,
        );
        return Vec\map(
            $decoded as KeyedContainer<_, _>,
            $row ==> $row as dict<_, _>
                |> \HH\Lib\Dict\map_keys($$, $key ==> (string)$key),
        );
    }

    private static function column(
        vec<dict<string, mixed>> $rows,
        string $key,
    ): vec<mixed> {
        return Vec\map($rows, $row ==> $row[$key] ?? null);
    }

    public async function testDisplayScheduleAsJsonWithTimezone(
    ): Awaitable<void> {
        $this->schedule->command('inspire')->daily();

        $data = await $this->json(vec['--timezone=America/Chicago']);

        self::assertCount(1, $data);
        self::assertSame('America/Chicago', idx($data[0], 'timezone'));
        self::assertStringContainsString(
            '-06:00',
            idx($data[0], 'next_due_date') as string,
        );
    }

    public async function testDisplayScheduleAsJsonUsesTheEventsOwnExpressionAndTimezone(
    ): Awaitable<void> {
        $this->schedule
            ->command('inspire')
            ->cron('0 9 * * *')
            ->timezone('Europe/Zurich');
        $this->schedule
            ->command('inspire')
            ->cron('0 9 * * *')
            ->timezone('America/New_York');
        $this->schedule->command('inspire')->cron('0 9 * * *');

        $data = await $this->json();

        self::assertCount(3, $data);

        self::assertSame('0 9 * * *', idx($data[0], 'expression'));
        self::assertSame('Europe/Zurich', idx($data[0], 'timezone'));
        self::assertSame(
            '2023-01-01 09:00:00 +01:00',
            idx($data[0], 'next_due_date'),
        );

        self::assertSame('0 9 * * *', idx($data[1], 'expression'));
        self::assertSame('America/New_York', idx($data[1], 'timezone'));
        self::assertSame(
            '2023-01-01 09:00:00 -05:00',
            idx($data[1], 'next_due_date'),
        );

        self::assertSame('0 9 * * *', idx($data[2], 'expression'));
        self::assertSame('UTC', idx($data[2], 'timezone'));
        self::assertSame(
            '2023-01-01 09:00:00 +00:00',
            idx($data[2], 'next_due_date'),
        );
    }

    <<DataProvider('daylightSavingTimeDatesProvider')>>
    public async function testDisplayScheduleAsJsonExpressionDoesNotChangeAcrossDaylightSavingTime(
        string $now,
    ): Awaitable<void> {
        $this->setTestNow($now);

        $this->schedule
            ->command('inspire')
            ->cron('5 0 1-28 * *')
            ->timezone('Europe/Amsterdam');
        $this->schedule
            ->command('inspire')
            ->cron('0 9 * * *')
            ->timezone('Europe/Zurich');

        $data = await $this->json();

        self::assertSame(
            vec['5 0 1-28 * *', '0 9 * * *'],
            self::column($data, 'expression'),
        );
        self::assertSame(
            vec['Europe/Amsterdam', 'Europe/Zurich'],
            self::column($data, 'timezone'),
        );
    }

    public async function testDisplayEmptySchedule(): Awaitable<void> {
        self::assertStringContainsString(
            'No scheduled tasks have been defined.',
            await $this->artisan(vec[]),
        );
    }

    public async function testDisplayEmptyScheduleAsJson(): Awaitable<void> {
        self::assertSame(vec[], await $this->json());
    }

    // Commands are scheduled by name rather than by command class.
    public async function testDisplayScheduleAsJsonWithEnvironmentData(
    ): Awaitable<void> {
        $this->schedule
            ->command('foo:command')
            ->quarterly()
            ->environments(vec['production']);
        $data = await $this->json();
        self::assertCount(1, $data);
        $environments =
            vec(($data[0]['environments'] ?? null) as KeyedContainer<_, _>);
        self::assertNotEmpty($environments);
        self::assertContains('production', $environments);
    }

    public async function testDisplayScheduleAsJsonWithOnOneServerData(
    ): Awaitable<void> {
        $this->schedule->command('foo:command')->quarterly()->onOneServer();
        $this->schedule->command('inspire')->everyMinute();
        $this->schedule
            ->call(async () ==> '')
            ->name('foo-callback')
            ->everyMinute()
            ->onOneServer();
        $data = await $this->json();
        self::assertCount(3, $data);
        self::assertSame(
            vec[true, false, true],
            self::column($data, 'on_one_server'),
        );
    }

    // The job row is a named callback here (jobs are typed commands).
    public async function testDisplayScheduleWithEnvironmentFilterAsJson(
    ): Awaitable<void> {
        $this->schedule
            ->command('foo:command')
            ->environments(vec['production'])
            ->everyMinute();
        $this->schedule
            ->command('inspire')
            ->environments(vec['local'])
            ->everyTwoMinutes();
        $this->schedule
            ->call(async () ==> null)
            ->name('FooJob')
            ->everyFiveMinutes();
        $data = await $this->json(vec['--environment=production']);
        self::assertCount(2, $data);
        self::assertSame('* * * * *', ($data[0]['expression'] ?? null));
        self::assertSame(
            self::artisanLine('foo:command'),
            ($data[0]['command'] ?? null),
        );
        self::assertSame(
            vec['production'],
            vec(($data[0]['environments'] ?? null) as KeyedContainer<_, _>),
        );
        self::assertSame('*/5 * * * *', ($data[1]['expression'] ?? null));
        self::assertEmpty(
            ($data[1]['environments'] ?? null) as KeyedContainer<_, _>,
        );
    }

    public async function testDisplayScheduleWithSortAsJson(): Awaitable<void> {
        $this->schedule->command('foo:command')->quarterly();
        $this->schedule->command('inspire')->twiceDaily(14, 18);
        $this->schedule->command('foobar', dict['a' => 'b'])->everyMinute();
        $data = await $this->json(vec['--next']);
        self::assertCount(3, $data);
        self::assertSame('* * * * *', ($data[0]['expression'] ?? null));
        self::assertSame('1 minute from now', (
            $data[0]['next_due_date_human'] ?? null
        ));
        self::assertSame(
            self::artisanLine(
                'foobar a='.
                \Illuminate\Support\ProcessUtils::escapeArgument('b'),
            ),
            ($data[0]['command'] ?? null),
        );
        self::assertSame('0 14,18 * * *', ($data[1]['expression'] ?? null));
        self::assertSame('14 hours from now', (
            $data[1]['next_due_date_human'] ?? null
        ));
        self::assertSame(
            self::artisanLine('inspire'),
            ($data[1]['command'] ?? null),
        );
        self::assertSame('0 0 1 1-12/3 *', ($data[2]['expression'] ?? null));
        self::assertSame('3 months from now', (
            $data[2]['next_due_date_human'] ?? null
        ));
        self::assertSame(
            self::artisanLine('foo:command'),
            ($data[2]['command'] ?? null),
        );
    }

    public async function testDisplayScheduleSubMinute(): Awaitable<void> {
        $this->schedule->command('inspire')->weekly()->everySecond();
        $this->schedule->command('inspire')->everyTwoSeconds();
        $this->schedule->command('inspire')->everyFiveSeconds();
        $this->schedule->command('inspire')->everyTenSeconds();
        $this->schedule->command('inspire')->everyFifteenSeconds();
        $this->schedule->command('inspire')->everyTwentySeconds();
        $this->schedule->command('inspire')->everyThirtySeconds();
        $output = await $this->artisan(vec[]);
        foreach (
            vec[
                '  * 0 * * 0 1s   php artisan inspire ............. Next Due: 1 second from now',
                '  * * * * * 2s   php artisan inspire ............ Next Due: 2 seconds from now',
                '  * * * * * 5s   php artisan inspire ............ Next Due: 5 seconds from now',
                '  * * * * * 10s  php artisan inspire ........... Next Due: 10 seconds from now',
                '  * * * * * 15s  php artisan inspire ........... Next Due: 15 seconds from now',
                '  * * * * * 20s  php artisan inspire ........... Next Due: 20 seconds from now',
                '  * * * * * 30s  php artisan inspire ........... Next Due: 30 seconds from now',
            ] as $line
        ) {
            self::assertStringContainsString(self::artisanRow($line), $output);
        }
    }

    // The Artisan script is artisan.hack, so listed commands read
    // "php artisan.hack" where Laravel's read "php artisan".
    private static function artisanLine(string $command): string {
        return 'php '.self::binary().' '.$command;
    }

    private static function binary(): string {
        return \HH\Lib\Str\trim(
            \Illuminate\Console\Application::artisanBinary(),
            '\'"',
        );
    }

    // A listing row with Laravel's "php artisan" replaced, and the dots
    // shortened to keep the row's width.
    private static function artisanRow(string $row): string {
        $binary = self::binary();
        $extra = \HH\Lib\Str\length($binary) - \HH\Lib\Str\length('artisan');
        return \preg_replace(
            '/ \.{'.$extra.'}/',
            ' ',
            \HH\Lib\Str\replace($row, 'php artisan ', 'php '.$binary.' '),
            1,
        ) as string;
    }

    public function daylightSavingTimeDatesProvider(): vec<(string)> {
        return vec[
            // summer time
            tuple('2026-09-30 12:00:00'),
            // winter time
            tuple('2026-10-28 12:00:00'),
        ];
    }

    public async function testDisplayScheduleAsJsonDoesNotSplitEventsIntoMultipleRows(
    ): Awaitable<void> {
        $this->schedule
            ->command('inspire')
            ->cron('0 0 1 1-12/3 *')
            ->timezone('Asia/Tokyo');

        $data = await $this->json();

        self::assertCount(1, $data);
        self::assertSame('0 0 1 1-12/3 *', idx($data[0], 'expression'));
        self::assertSame('Asia/Tokyo', idx($data[0], 'timezone'));
    }

    public async function testDisplayScheduleAsJsonConvertsEventsToTheTimezoneOption(
    ): Awaitable<void> {
        $this->schedule
            ->command('inspire')
            ->cron('0 9 * * *')
            ->timezone('Europe/Zurich');
        $this->schedule->command('inspire')->daily();

        $data = await $this->json(vec['--timezone=UTC']);

        self::assertSame(
            vec['0 8 * * *', '0 0 * * *'],
            self::column($data, 'expression'),
        );
        self::assertSame(vec['UTC', 'UTC'], self::column($data, 'timezone'));
        self::assertSame(
            '2023-01-01 08:00:00 +00:00',
            idx($data[0], 'next_due_date'),
        );
    }

    public function expressionTimezoneConversionProvider(
    ): vec<(string, string, ?string, vec<string>)> {
        return vec[
            // same timezone
            tuple('0 8 * * *', 'UTC', null, vec['0 8 * * *']),
            // every minute
            tuple('* * * * *', 'America/New_York', null, vec['* * * * *']),
            // every five minutes
            tuple('*/5 * * * *', 'Asia/Tokyo', null, vec['*/5 * * * *']),
            // every two hours
            tuple('0 */2 * * *', 'Asia/Tokyo', null, vec['0 1-23/2 * * *']),
            // every odd hour
            tuple('0 1-23/2 * * *', 'Asia/Tokyo', null, vec['0 */2 * * *']),
            // quarterly step month
            tuple(
                '0 0 1 1-12/3 *',
                'Asia/Tokyo',
                null,
                vec['0 15 31 3,12 *', '0 15 30 6,9 *'],
            ),
            // weekdays range
            tuple('0 8 * * 1-5', 'Asia/Tokyo', null, vec['0 23 * * 0-4']),
            // daily LA to UTC
            tuple('0 8 * * *', 'America/Los_Angeles', null, vec['0 16 * * *']),
            // daily Tokyo to UTC
            tuple('0 14 * * *', 'Asia/Tokyo', null, vec['0 5 * * *']),
            // --timezone flag
            tuple('0 0 * * *', 'UTC', 'Asia/Tokyo', vec['0 9 * * *']),
            // hour wraps forward
            tuple('0 23 * * *', 'Asia/Tokyo', null, vec['0 14 * * *']),
            // hour wraps backward
            tuple('0 2 * * *', 'America/Los_Angeles', null, vec['0 10 * * *']),
            // Kolkata +5:30
            tuple('0 8 * * *', 'Asia/Kolkata', null, vec['30 2 * * *']),
            // Kathmandu +5:45
            tuple('0 8 * * *', 'Asia/Kathmandu', null, vec['15 2 * * *']),
            // twice daily Tokyo
            tuple('0 9,17 * * *', 'Asia/Tokyo', null, vec['0 0,8 * * *']),
            // twice daily Tokyo wrapping
            tuple('0 13,22 * * *', 'Asia/Tokyo', null, vec['0 4,13 * * *']),
            // twice daily LA mixed carry
            tuple(
                '0 13,17 * * *',
                'America/Los_Angeles',
                null,
                vec['0 1,21 * * *'],
            ),
            // twice daily Tokyo mixed carry
            tuple('0 3,20 * * *', 'Asia/Tokyo', null, vec['0 11,18 * * *']),
            // weekly Monday night LA
            tuple('0 22 * * 1', 'America/Los_Angeles', null, vec['0 6 * * 2']),
            // weekly Wednesday morning Tokyo
            tuple('0 3 * * 3', 'Asia/Tokyo', null, vec['0 18 * * 2']),
            // weekly Sunday night LA
            tuple('0 22 * * 0', 'America/Los_Angeles', null, vec['0 6 * * 1']),
            // weekly Saturday morning Tokyo
            tuple('0 3 * * 6', 'Asia/Tokyo', null, vec['0 18 * * 5']),
            // monthly 15th Tokyo (no day wrap)
            tuple('0 12 15 * *', 'Asia/Tokyo', null, vec['0 3 15 * *']),
            // monthly 15th Tokyo (day wraps back)
            tuple('0 8 15 * *', 'Asia/Tokyo', null, vec['0 23 14 * *']),
            // monthly 1st Tokyo (day wraps back)
            tuple('0 1 1 * *', 'Asia/Tokyo', null, vec['0 1 1 * *']),
            // monthly 1st LA (day wraps forward)
            tuple('0 22 1 * *', 'America/Los_Angeles', null, vec['0 6 2 * *']),
            // yearly Jan 1 Tokyo
            tuple('0 1 1 1 *', 'Asia/Tokyo', null, vec['0 16 31 12 *']),
            // yearly Jul 1 Tokyo
            tuple('0 1 1 7 *', 'Asia/Tokyo', null, vec['0 16 30 6 *']),
            // yearly Dec 31 LA
            tuple(
                '0 22 31 12 *',
                'America/Los_Angeles',
                null,
                vec['0 6 1 1 *'],
            ),
            // dom 31 across months
            tuple(
                '0 1 31 * *',
                'Asia/Tokyo',
                null,
                vec['0 16 30 1,3,5,7,8,10,12 *'],
            ),
            // twice monthly Tokyo (no wrap)
            tuple('0 12 1,16 * *', 'Asia/Tokyo', null, vec['0 3 1,16 * *']),
            // twice monthly Tokyo (wraps)
            tuple('0 1 1,16 * *', 'Asia/Tokyo', null, vec['0 1 1,16 * *']),
            // weekends LA night
            tuple(
                '0 22 * * 0,6',
                'America/Los_Angeles',
                null,
                vec['0 6 * * 0,1'],
            ),
            // hourly at 30 Kolkata
            tuple('30 * * * *', 'Asia/Kolkata', null, vec['0 * * * *']),
            // hourly at 0 Kolkata
            tuple('0 * * * *', 'Asia/Kolkata', null, vec['30 * * * *']),
            // comma minutes Kolkata mixed carry
            tuple(
                '15,45 8 * * *',
                'Asia/Kolkata',
                null,
                vec['45 2 * * *', '15 3 * * *'],
            ),
            // hour range NY
            tuple('0 0-4 * * *', 'America/New_York', null, vec['0 5-9 * * *']),
            // hour range with minute step Amsterdam
            tuple(
                '*/10 8-23 * * *',
                'Europe/Amsterdam',
                null,
                vec['*/10 7-22 * * *'],
            ),
            // hour range with minute step Johannesburg
            tuple(
                '*/10 8-23 * * *',
                'Africa/Johannesburg',
                null,
                vec['*/10 6-21 * * *'],
            ),
            // hour range LA
            tuple(
                '0 8-11 * * *',
                'America/Los_Angeles',
                null,
                vec['0 16-19 * * *'],
            ),
            // minute step Kolkata
            tuple('*/10 * * * *', 'Asia/Kolkata', null, vec['*/10 * * * *']),
            // hour range Kolkata
            tuple('0 9-17 * * *', 'Asia/Kolkata', null, vec['30 3-11 * * *']),
            // hour range Kathmandu
            tuple('0 9-11 * * *', 'Asia/Kathmandu', null, vec['15 3-5 * * *']),
            // weeknights range LA
            tuple(
                '0 22 * * 1-5',
                'America/Los_Angeles',
                null,
                vec['0 6 * * 2-6'],
            ),
            // dow range wraps through Sunday
            tuple('0 3 * * 0-2', 'Asia/Tokyo', null, vec['0 18 * * 0,1,6']),
            // hour step with fixed day
            tuple(
                '0 */2 15 * *',
                'Asia/Tokyo',
                null,
                vec['0 15-23/2 14 * *', '0 1-13/2 15 * *'],
            ),
            // wildcard hour with fixed day
            tuple(
                '30 * 15 * *',
                'Asia/Tokyo',
                null,
                vec['30 15-23 14 * *', '30 0-14 15 * *'],
            ),
            // wildcard minute with half-hour offset
            tuple(
                '* 8 * * *',
                'Asia/Kolkata',
                null,
                vec['30-59 2 * * *', '0-29 3 * * *'],
            ),
            // named dow range needing shift
            tuple(
                '0 8 * * MON-FRI',
                'Asia/Tokyo',
                null,
                vec['0 8 * * MON-FRI'],
            ),
            // named dow without day carry
            tuple('0 14 * * MON', 'Asia/Tokyo', null, vec['0 5 * * MON']),
            // wildcard dom restricted month
            tuple(
                '0 1 * 1 *',
                'Asia/Tokyo',
                null,
                vec['0 16 31 12 *', '0 16 1-30 1 *'],
            ),
            // dom and dow both restricted
            tuple('0 1 1 3 1', 'Asia/Tokyo', null, vec['0 1 1 3 1']),
            // dow with restricted month
            tuple('0 1 * 1 1', 'Asia/Tokyo', null, vec['0 1 * 1 1']),
            // into February
            tuple('0 1 1 3 *', 'Asia/Tokyo', null, vec['0 1 1 3 *']),
            // out of February
            tuple(
                '0 23 28 2 *',
                'America/Los_Angeles',
                null,
                vec['0 23 28 2 *'],
            ),
            // February 29th
            tuple('0 1 29 2 *', 'Asia/Tokyo', null, vec['0 1 29 2 *']),
            // wildcard dom in February
            tuple('0 1 * 2 *', 'Asia/Tokyo', null, vec['0 1 * 2 *']),
            // within February
            tuple('0 1 15 2 *', 'Asia/Tokyo', null, vec['0 16 14 2 *']),
            // into February 1st
            tuple('0 22 31 1 *', 'America/Los_Angeles', null, vec['0 6 1 2 *']),
            // two-day carry forward
            tuple(
                '0 23 31 1 *',
                'Etc/GMT+12',
                'Pacific/Kiritimati',
                vec['0 1 2 2 *'],
            ),
            // two-day carry backward
            tuple(
                '0 0 1 4 *',
                'Pacific/Kiritimati',
                'Etc/GMT+12',
                vec['0 22 30 3 *'],
            ),
        ];
    }

    <<DataProvider('expressionTimezoneConversionProvider')>>
    public async function testExpressionTimezoneConversion(
        string $expression,
        string $eventTimezone,
        ?string $displayTimezone,
        vec<string> $expectedExpressions,
    ): Awaitable<void> {
        $this->schedule
            ->command('inspire')
            ->cron($expression)
            ->timezone($eventTimezone);

        $data =
            await $this->json(vec['--timezone='.($displayTimezone ?? 'UTC')]);

        self::assertCount(C\count($expectedExpressions), $data);

        foreach ($expectedExpressions as $index => $expected) {
            self::assertSame($expected, idx($data[$index], 'expression'));
        }
    }

    public async function testExpressionTimezoneConversionUsesOffsetAtNextRunDate(
    ): Awaitable<void> {
        // Listed during BST (UTC+1), but both events next run after DST has
        // ended, so they convert with the UTC+0 offset in effect when they
        // run.
        $this->setTestNow('2023-10-29 00:00:00');

        $this->schedule
            ->command('inspire')
            ->cron('0 0 30 10 *')
            ->timezone('Europe/London');
        $this->schedule
            ->command('inspire')
            ->cron('0 0 30 6 *')
            ->timezone('Europe/London');

        $data = await $this->json(vec['--timezone=UTC']);

        self::assertSame(
            vec['0 0 30 10 *', '0 23 29 6 *'],
            self::column($data, 'expression'),
        );
    }

    public async function testExpressionTimezoneConversionAcrossDstTransitionUsesOffsetAtNextRunDate(
    ): Awaitable<void> {
        $this->setTestNow('2024-10-26 22:30:00');

        $this->schedule
            ->command('inspire')
            ->cron('0 0,2 * * *')
            ->timezone('Europe/London');

        $data = await $this->json(vec['--timezone=UTC']);

        self::assertSame(
            vec['0 1,23 * * *'],
            self::column($data, 'expression'),
        );
    }

    public async function testExpressionTimezoneConversionForMonthlyEventWhoseNextRunsStraddleDstTransition(
    ): Awaitable<void> {
        // The next run (October 1st) is in BST (UTC+1), the one after
        // (November 1st) is in GMT (UTC+0).
        $this->setTestNow('2024-09-15 00:00:00');

        $this->schedule
            ->command('inspire')
            ->monthlyOn(1, '09:00')
            ->timezone('Europe/London');

        $data = await $this->json(vec['--timezone=UTC']);

        self::assertSame(vec['0 8 1 * *'], self::column($data, 'expression'));
    }

    public async function testDisplayScheduleCliSplitsExpressionWhenMixedCarry(
    ): Awaitable<void> {
        // 13+8=21 (no carry), 17+8=1 (carry +1) - the fixed day forces two
        // CLI rows
        $this->schedule
            ->command('inspire')
            ->cron('0 13,17 1 * *')
            ->timezone('America/Los_Angeles');

        $output = await $this->artisan(vec[]);

        self::assertStringContainsString('0 21 1 * *', $output);
        self::assertStringContainsString('0 1  2 * *', $output);
    }

    public async function testDisplayScheduleCliMergesMixedCarryWhenDaysAreWildcards(
    ): Awaitable<void> {
        // 13+8=21 (no carry), 17+8=1 (carry +1) - wildcard days merge into
        // one CLI row
        $this->schedule
            ->command('inspire')
            ->twiceDaily(13, 17)
            ->timezone('America/Los_Angeles');

        self::assertStringContainsString(
            '0 1,21 * * *',
            await $this->artisan(vec[]),
        );
    }

    public async function testDisplayScheduleCliConvertsExpression(
    ): Awaitable<void> {
        // 8:00 AM LA (UTC-8 in January) = 16:00 UTC
        $this->schedule
            ->command('inspire')
            ->dailyAt('08:00')
            ->timezone('America/Los_Angeles');

        self::assertStringContainsString(
            '0 16 * * *',
            await $this->artisan(vec[]),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_list_command_test(
): Awaitable<void> {
    await (new ScheduleListCommandTest())->run();
}
