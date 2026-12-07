namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Support\Lottery;

/**
 * Ported from laravel/framework tests/Support/LotteryTest.php (13.x).
 * Left out: testItCanBePassedAsCallable, since Hack has no __invoke and
 * winner callbacks take no arguments; choose() is the way to draw.
 * A whole-number chance without "out of" is a float here, so 1.0 and 0.0
 * stand in for Laravel's 1 and 0 where the test passes no "out of".
 */
final class LotteryTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple('testItCanWin', async () ==> $this->testItCanWin()),
            tuple('testItCanLose', async () ==> $this->testItCanLose()),
            tuple(
                'testItCanReturnValues',
                async () ==> $this->testItCanReturnValues(),
            ),
            tuple(
                'testItCanChooseSeveralTimes',
                async () ==> $this->testItCanChooseSeveralTimes(),
            ),
            tuple(
                'testWithoutSpecifiedClosuresBooleansAreReturned',
                async () ==>
                    $this->testWithoutSpecifiedClosuresBooleansAreReturned(),
            ),
            tuple(
                'testItCanForceWinningResultInTests',
                async () ==> $this->testItCanForceWinningResultInTests(),
            ),
            tuple(
                'testItCanForceLosingResultInTests',
                async () ==> $this->testItCanForceLosingResultInTests(),
            ),
            tuple(
                'testItCanForceTheResultViaSequence',
                async () ==> $this->testItCanForceTheResultViaSequence(),
            ),
            tuple(
                'testItCanHandleMissingSequenceItems',
                async () ==> $this->testItCanHandleMissingSequenceItems(),
            ),
            tuple(
                'testItThrowsForFloatsOverOne',
                async () ==> $this->testItThrowsForFloatsOverOne(),
            ),
            tuple(
                'testItThrowsForOutOfLessThanOne',
                async () ==> $this->testItThrowsForOutOfLessThanOne(),
            ),
            tuple(
                'testItCanWinWithFloat',
                async () ==> $this->testItCanWinWithFloat(),
            ),
            tuple(
                'testItCanLoseWithFloat',
                async () ==> $this->testItCanLoseWithFloat(),
            ),
        ];
    }

    <<__Override>>
    protected function tearDown(): void {
        Lottery::determineResultNormally();
    }

    public function testItCanWin(): void {
        $wins = new \HH\Lib\Ref(false);
        Lottery::odds(1, 1)
            ->winner(() ==> {
                $wins->value = true;
                return null;
            })
            ->choose();
        self::assertTrue($wins->value);
    }

    public function testItCanLose(): void {
        $wins = new \HH\Lib\Ref(false);
        $loses = new \HH\Lib\Ref(false);
        Lottery::odds(0, 1)
            ->winner(() ==> {
                $wins->value = true;
                return null;
            })
            ->loser(() ==> {
                $loses->value = true;
                return null;
            })
            ->choose();
        self::assertFalse($wins->value);
        self::assertTrue($loses->value);
    }

    public function testItCanReturnValues(): void {
        $win = Lottery::odds(1, 1)->winner(() ==> 'win')->choose();
        self::assertSame('win', $win);

        $lose = Lottery::odds(0, 1)->loser(() ==> 'lose')->choose();
        self::assertSame('lose', $lose);
    }

    public function testItCanChooseSeveralTimes(): void {
        $results = Lottery::odds(1, 1)->winner(() ==> 'win')->choose(2);
        self::assertSame(vec['win', 'win'], $results);

        $results = Lottery::odds(0, 1)->loser(() ==> 'lose')->choose(2);
        self::assertSame(vec['lose', 'lose'], $results);
    }

    public function testWithoutSpecifiedClosuresBooleansAreReturned(): void {
        $win = Lottery::odds(1, 1)->choose();
        self::assertTrue($win);

        $lose = Lottery::odds(0, 1)->choose();
        self::assertFalse($lose);
    }

    public function testItCanForceWinningResultInTests(): void {
        $result = new \HH\Lib\Ref<mixed>(null);
        Lottery::alwaysWin(() ==> {
            $result->value =
                Lottery::odds(1, 2)->winner(() ==> 'winner')->choose(10);
        });
        self::assertSame(
            vec[
                'winner',
                'winner',
                'winner',
                'winner',
                'winner',
                'winner',
                'winner',
                'winner',
                'winner',
                'winner',
            ],
            $result->value,
        );
    }

    public function testItCanForceLosingResultInTests(): void {
        $result = new \HH\Lib\Ref<mixed>(null);
        Lottery::alwaysLose(() ==> {
            $result->value =
                Lottery::odds(1, 2)->loser(() ==> 'loser')->choose(10);
        });
        self::assertSame(
            vec[
                'loser',
                'loser',
                'loser',
                'loser',
                'loser',
                'loser',
                'loser',
                'loser',
                'loser',
                'loser',
            ],
            $result->value,
        );
    }

    public function testItCanForceTheResultViaSequence(): void {
        Lottery::forceResultWithSequence(
            vec[
                true,
                false,
                true,
                false,
                true,
                false,
                true,
                false,
                true,
                false,
            ],
            null,
        );

        $result = Lottery::odds(1, 100)
            ->winner(() ==> 'winner')
            ->loser(() ==> 'loser')
            ->choose(10);

        self::assertSame(
            vec[
                'winner',
                'loser',
                'winner',
                'loser',
                'winner',
                'loser',
                'winner',
                'loser',
                'winner',
                'loser',
            ],
            $result,
        );
    }

    public function testItCanHandleMissingSequenceItems(): void {
        Lottery::forceResultWithSequence(
            dict[0 => true, 1 => true, 3 => true],
            ($_, $_) ==> {
                throw new \RuntimeException('Missing key in sequence.');
            },
        );
        $lottery = () ==> Lottery::odds(1, 10000)
            ->winner(() ==> 'winner')
            ->loser(() ==> 'loser');

        self::assertSame('winner', $lottery()->choose());
        self::assertSame('winner', $lottery()->choose());
        self::assertThrows(
            \RuntimeException::class,
            () ==> $lottery()->choose(),
            'Missing key in sequence.',
        );
    }

    public function testItThrowsForFloatsOverOne(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> new Lottery(1.1),
            'Float must not be greater than 1.',
        );
    }

    public function testItThrowsForOutOfLessThanOne(): void {
        self::assertThrows(\RuntimeException::class, () ==> new Lottery(1, 0));
    }

    public function testItCanWinWithFloat(): void {
        $wins = new \HH\Lib\Ref(false);
        Lottery::odds(1.0)
            ->winner(() ==> {
                $wins->value = true;
                return null;
            })
            ->choose();
        self::assertTrue($wins->value);
    }

    public function testItCanLoseWithFloat(): void {
        $wins = new \HH\Lib\Ref(false);
        $loses = new \HH\Lib\Ref(false);
        Lottery::odds(0.0)
            ->winner(() ==> {
                $wins->value = true;
                return null;
            })
            ->loser(() ==> {
                $loses->value = true;
                return null;
            })
            ->choose();
        self::assertFalse($wins->value);
        self::assertTrue($loses->value);
    }
}

<<__EntryPoint>>
async function laravel_support_lottery_test(): Awaitable<void> {
    await (new LotteryTest())->run();
}
