namespace Hacklar\Test\Laravel\Console\Scheduling;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Scheduling\Event;

/**
 * Port of laravel/framework tests/Console/Scheduling/FrequencyTest.php.
 *
 * The event's frozen Hacklar\Clock stands in for Carbon::setTestNow in
 * testLastDayOfMonth. Left out: testFrequencyMacro, as events have no
 * macros.
 */
final class FrequencyTest extends TestCase {
    private Event $event;

    public function __construct() {
        $this->event = self::newEvent();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->event = self::newEvent();
    }

    private static function newEvent(): Event {
        // 2020-10-10 10:10:10 UTC.
        return new Event(
            new FakeEventMutex(),
            'php foo',
            null,
            new Clock('UTC', 1602324610),
        );
    }

    public function testEveryMinute(): void {
        self::assertSame('* * * * *', $this->event->getExpression());
        self::assertSame(
            '* * * * *',
            $this->event->everyMinute()->getExpression(),
        );
    }

    public function testEveryXMinutes(): void {
        self::assertSame(
            '*/2 * * * *',
            $this->event->everyTwoMinutes()->getExpression(),
        );
        self::assertSame(
            '*/3 * * * *',
            $this->event->everyThreeMinutes()->getExpression(),
        );
        self::assertSame(
            '*/4 * * * *',
            $this->event->everyFourMinutes()->getExpression(),
        );
        self::assertSame(
            '*/5 * * * *',
            $this->event->everyFiveMinutes()->getExpression(),
        );
        self::assertSame(
            '*/10 * * * *',
            $this->event->everyTenMinutes()->getExpression(),
        );
        self::assertSame(
            '*/15 * * * *',
            $this->event->everyFifteenMinutes()->getExpression(),
        );
        self::assertSame(
            '*/30 * * * *',
            $this->event->everyThirtyMinutes()->getExpression(),
        );
    }

    public function testDaily(): void {
        self::assertSame('0 0 * * *', $this->event->daily()->getExpression());
    }

    public function testDailyAt(): void {
        self::assertSame(
            '8 13 * * *',
            $this->event->dailyAt('13:08')->getExpression(),
        );
    }

    public function testDailyAtParsesMinutesAndIgnoresSecondsWhenSecondsAreDefined(
    ): void {
        self::assertSame(
            '8 13 * * *',
            $this->event->dailyAt('13:08:10')->getExpression(),
        );
    }

    public function testTwiceDaily(): void {
        self::assertSame(
            '0 3,15 * * *',
            $this->event->twiceDaily(3, 15)->getExpression(),
        );
    }

    public function testTwiceDailyAt(): void {
        self::assertSame(
            '5 3,15 * * *',
            $this->event->twiceDailyAt(3, 15, 5)->getExpression(),
        );
    }

    public function testWeekly(): void {
        self::assertSame('0 0 * * 0', $this->event->weekly()->getExpression());
    }

    public function testWeeklyOn(): void {
        self::assertSame(
            '0 8 * * 1',
            $this->event->weeklyOn(1, '8:00')->getExpression(),
        );
    }

    public function testOverrideWithHourly(): void {
        self::assertSame(
            '0 * * * *',
            $this->event->everyFiveMinutes()->hourly()->getExpression(),
        );
        self::assertSame(
            '37 * * * *',
            $this->event->hourlyAt(37)->getExpression(),
        );
        self::assertSame(
            '*/10 * * * *',
            $this->event->hourlyAt('*/10')->getExpression(),
        );
        self::assertSame(
            '15,30,45 * * * *',
            $this->event->hourlyAt(vec[15, 30, 45])->getExpression(),
        );
    }

    public function testHourly(): void {
        self::assertSame(
            '0 1-23/2 * * *',
            $this->event->everyOddHour()->getExpression(),
        );
        self::assertSame(
            '0 */2 * * *',
            $this->event->everyTwoHours()->getExpression(),
        );
        self::assertSame(
            '0 */3 * * *',
            $this->event->everyThreeHours()->getExpression(),
        );
        self::assertSame(
            '0 */4 * * *',
            $this->event->everyFourHours()->getExpression(),
        );
        self::assertSame(
            '0 */6 * * *',
            $this->event->everySixHours()->getExpression(),
        );

        self::assertSame(
            '37 1-23/2 * * *',
            $this->event->everyOddHour(37)->getExpression(),
        );
        self::assertSame(
            '37 */2 * * *',
            $this->event->everyTwoHours(37)->getExpression(),
        );
        self::assertSame(
            '37 */3 * * *',
            $this->event->everyThreeHours(37)->getExpression(),
        );
        self::assertSame(
            '37 */4 * * *',
            $this->event->everyFourHours(37)->getExpression(),
        );
        self::assertSame(
            '37 */6 * * *',
            $this->event->everySixHours(37)->getExpression(),
        );

        self::assertSame(
            '*/10 1-23/2 * * *',
            $this->event->everyOddHour('*/10')->getExpression(),
        );
        self::assertSame(
            '*/10 */2 * * *',
            $this->event->everyTwoHours('*/10')->getExpression(),
        );
        self::assertSame(
            '*/10 */3 * * *',
            $this->event->everyThreeHours('*/10')->getExpression(),
        );
        self::assertSame(
            '*/10 */4 * * *',
            $this->event->everyFourHours('*/10')->getExpression(),
        );
        self::assertSame(
            '*/10 */6 * * *',
            $this->event->everySixHours('*/10')->getExpression(),
        );

        self::assertSame(
            '15,30,45 1-23/2 * * *',
            $this->event->everyOddHour(vec[15, 30, 45])->getExpression(),
        );
        self::assertSame(
            '15,30,45 */2 * * *',
            $this->event->everyTwoHours(vec[15, 30, 45])->getExpression(),
        );
        self::assertSame(
            '15,30,45 */3 * * *',
            $this->event->everyThreeHours(vec[15, 30, 45])->getExpression(),
        );
        self::assertSame(
            '15,30,45 */4 * * *',
            $this->event->everyFourHours(vec[15, 30, 45])->getExpression(),
        );
        self::assertSame(
            '15,30,45 */6 * * *',
            $this->event->everySixHours(vec[15, 30, 45])->getExpression(),
        );
    }

    public function testMonthly(): void {
        self::assertSame('0 0 1 * *', $this->event->monthly()->getExpression());
    }

    public function testMonthlyOn(): void {
        self::assertSame(
            '0 15 4 * *',
            $this->event->monthlyOn(4, '15:00')->getExpression(),
        );
    }

    public function testLastDayOfMonth(): void {
        self::assertSame(
            '0 0 31 * *',
            $this->event->lastDayOfMonth()->getExpression(),
        );
    }

    public function testTwiceMonthly(): void {
        self::assertSame(
            '0 0 1,16 * *',
            $this->event->twiceMonthly(1, 16)->getExpression(),
        );
    }

    public function testTwiceMonthlyAtTime(): void {
        self::assertSame(
            '30 1 1,16 * *',
            $this->event->twiceMonthly(1, 16, '1:30')->getExpression(),
        );
    }

    public function testMonthlyOnWithMinutes(): void {
        self::assertSame(
            '15 15 4 * *',
            $this->event->monthlyOn(4, '15:15')->getExpression(),
        );
    }

    public function testWeekdaysDaily(): void {
        self::assertSame(
            '0 0 * * 1-5',
            $this->event->weekdays()->daily()->getExpression(),
        );
    }

    public function testWeekdaysHourly(): void {
        self::assertSame(
            '0 * * * 1-5',
            $this->event->weekdays()->hourly()->getExpression(),
        );
    }

    public function testWeekdays(): void {
        self::assertSame(
            '* * * * 1-5',
            $this->event->weekdays()->getExpression(),
        );
    }

    public function testWeekends(): void {
        self::assertSame(
            '* * * * 6,0',
            $this->event->weekends()->getExpression(),
        );
    }

    public function testSundays(): void {
        self::assertSame('* * * * 0', $this->event->sundays()->getExpression());
    }

    public function testMondays(): void {
        self::assertSame('* * * * 1', $this->event->mondays()->getExpression());
    }

    public function testTuesdays(): void {
        self::assertSame(
            '* * * * 2',
            $this->event->tuesdays()->getExpression(),
        );
    }

    public function testWednesdays(): void {
        self::assertSame(
            '* * * * 3',
            $this->event->wednesdays()->getExpression(),
        );
    }

    public function testThursdays(): void {
        self::assertSame(
            '* * * * 4',
            $this->event->thursdays()->getExpression(),
        );
    }

    public function testFridays(): void {
        self::assertSame('* * * * 5', $this->event->fridays()->getExpression());
    }

    public function testSaturdays(): void {
        self::assertSame(
            '* * * * 6',
            $this->event->saturdays()->getExpression(),
        );
    }

    public function testQuarterly(): void {
        self::assertSame(
            '0 0 1 1-12/3 *',
            $this->event->quarterly()->getExpression(),
        );
    }

    public function testQuarterlyOn(): void {
        self::assertSame(
            '0 15 4 1-12/3 *',
            $this->event->quarterlyOn(4, '15:00')->getExpression(),
        );
    }

    public function testYearly(): void {
        self::assertSame('0 0 1 1 *', $this->event->yearly()->getExpression());
    }

    public function testYearlyOn(): void {
        self::assertSame(
            '8 15 5 4 *',
            $this->event->yearlyOn(4, 5, '15:08')->getExpression(),
        );
    }

    public function testYearlyOnMondaysOnly(): void {
        self::assertSame(
            '1 9 * 7 1',
            $this->event->mondays()->yearlyOn(7, '*', '09:01')->getExpression(),
        );
    }

    public function testYearlyOnTuesdaysAndDayOfMonth20(): void {
        self::assertSame(
            '1 9 20 7 2',
            $this->event->tuesdays()->yearlyOn(7, 20, '09:01')->getExpression(),
        );
    }
}

<<__EntryPoint>>
async function laravel_console_scheduling_frequency_test(): Awaitable<void> {
    await (new FrequencyTest())->run();
}
