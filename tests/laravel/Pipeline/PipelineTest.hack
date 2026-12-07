namespace Hacklar\Test\Laravel\Pipeline;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Contracts\Pipeline\Destination;
use type Illuminate\Pipeline\Pipeline;

/**
 * Port of laravel/framework tests/Pipeline/PipelineTest.php.
 *
 * Pipes are typed functions, so PipelineTestPipeOne's handle method is
 * passed as a lambda that calls it, and the $_SERVER globals the upstream
 * pipes write to are a dict on the test.
 * Left out: testPipelineUsageWithInvokableObjects and
 * testPipelineUsageWithInvokableClass — Hack has no __invoke objects.
 * Left out: the half of testPipelineUsageWithCallable that passes a single
 * pipe rather than a list — through() takes a vec.
 * Left out: testPipelineUsageWithParameters,
 * testPipelineViaChangesTheMethodBeingCalledOnThePipes,
 * testPipelineThrowsExceptionOnResolveWithoutContainer and
 * testPipelineThrowsExceptionWhenUsingTransactionsWithoutContainer — they
 * resolve pipes from class-name strings through the container, which needs
 * dynamic calls.
 */
final class PipelineTest extends TestCase {
    private dict<string, mixed> $server = dict[];

    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testPipelineBasicUsage',
                () ==> $this->testPipelineBasicUsage(),
            ),
            tuple(
                'testPipelineUsageWithObjects',
                () ==> $this->testPipelineUsageWithObjects(),
            ),
            tuple(
                'testPipelineUsageWithCallable',
                () ==> $this->testPipelineUsageWithCallable(),
            ),
            tuple(
                'testPipelineUsageWithPipe',
                () ==> $this->testPipelineUsageWithPipe(),
            ),
            tuple(
                'testPipelineThroughMethodOverwritesPreviouslySetAndAppendedPipes',
                () ==> $this
                    ->testPipelineThroughMethodOverwritesPreviouslySetAndAppendedPipes(),
            ),
            tuple(
                'testThenMethodIsNotCalledIfThePipeReturns',
                () ==> $this->testThenMethodIsNotCalledIfThePipeReturns(),
            ),
            tuple(
                'testThenMethodInputValue',
                () ==> $this->testThenMethodInputValue(),
            ),
            tuple(
                'testPipelineThenReturnMethodRunsPipelineThenReturnsPassable',
                () ==> $this
                    ->testPipelineThenReturnMethodRunsPipelineThenReturnsPassable(),
            ),
            tuple(
                'testPipelineConditionable',
                () ==> $this->testPipelineConditionable(),
            ),
            tuple('testPipelineFinally', () ==> $this->testPipelineFinally()),
            tuple(
                'testPipelineFinallyMethodWhenChainIsStopped',
                () ==> $this->testPipelineFinallyMethodWhenChainIsStopped(),
            ),
            tuple(
                'testPipelineFinallyOrder',
                () ==> $this->testPipelineFinallyOrder(),
            ),
            tuple(
                'testPipelineFinallyWhenExceptionOccurs',
                () ==> $this->testPipelineFinallyWhenExceptionOccurs(),
            ),
        ];
    }

    <<__Override>>
    protected function tearDown(): void {
        $this->server = dict[];
    }

    // PipelineTestPipeOne::handle, recording the value it saw.
    private function pipeOne<T>(): (function(
        T,
        Destination<T, T>,
    ): Awaitable<T>) {
        return async ($piped, $next) ==> {
            $this->server['__test.pipe.one'] = $piped;
            return await $next($piped);
        };
    }

    public async function testPipelineBasicUsage(): Awaitable<void> {
        $pipeTwo = async (
            string $piped,
            Destination<string, string> $next,
        ) ==> {
            $this->server['__test.pipe.two'] = $piped;
            return await $next($piped);
        };

        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->through(vec[$this->pipeOne<string>(), $pipeTwo])
            ->then(async $piped ==> $piped);

        self::assertSame('foo', $result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));
        self::assertSame('foo', ($this->server['__test.pipe.two'] ?? null));
    }

    public async function testPipelineUsageWithObjects(): Awaitable<void> {
        $pipe = new PipelineTestPipeOne();
        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->through(vec[
                (string $piped, Destination<string, string> $next) ==>
                    $pipe->handle($this, $piped, $next),
            ])
            ->then(async $piped ==> $piped);

        self::assertSame('foo', $result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));
    }

    public function record(string $key, mixed $value): void {
        $this->server[$key] = $value;
    }

    public async function testPipelineUsageWithCallable(): Awaitable<void> {
        $function = async (
            string $piped,
            Destination<string, string> $next,
        ) ==> {
            $this->server['__test.pipe.one'] = 'foo';
            return await $next($piped);
        };

        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->through(vec[$function])
            ->then(async $piped ==> $piped);

        self::assertSame('foo', $result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));
    }

    public async function testPipelineUsageWithPipe(): Awaitable<void> {
        $object = new PipelineTestValue();

        $function = async (
            PipelineTestValue $object,
            Destination<PipelineTestValue, PipelineTestValue> $next,
        ) ==> {
            $object->value++;
            return await $next($object);
        };

        $result = await (new Pipeline<PipelineTestValue, PipelineTestValue>())
            ->send($object)
            ->through(vec[$function])
            ->pipe(vec[$function])
            ->then(async $piped ==> $piped);

        self::assertSame($object, $result);
        self::assertSame(2, $object->value);
    }

    public async function testPipelineThroughMethodOverwritesPreviouslySetAndAppendedPipes(
    ): Awaitable<void> {
        $object = new PipelineTestValue();

        $function = async (
            PipelineTestValue $object,
            Destination<PipelineTestValue, PipelineTestValue> $next,
        ) ==> {
            $object->value++;
            return await $next($object);
        };

        $result = await (new Pipeline<PipelineTestValue, PipelineTestValue>())
            ->send($object)
            ->through(vec[$function])
            ->pipe(vec[$function])
            ->through(vec[$function])
            ->then(async $piped ==> $piped);

        self::assertSame($object, $result);
        self::assertSame(1, $object->value);
    }

    public async function testThenMethodIsNotCalledIfThePipeReturns(
    ): Awaitable<void> {
        $this->server['__test.pipe.then'] = '(*_*)';
        $this->server['__test.pipe.second'] = '(*_*)';

        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->through(vec[
                async ($_value, $_next) ==> 'm(-_-)m',
                async ($_value, $_next) ==> {
                    $this->server['__test.pipe.second'] = 'm(-_-)m';
                    return 'm(-_-)m';
                },
            ])
            ->then(async $piped ==> {
                $this->server['__test.pipe.then'] = '(0_0)';
                return $piped;
            });

        self::assertSame('m(-_-)m', $result);
        // The then callback is not called.
        self::assertSame('(*_*)', ($this->server['__test.pipe.then'] ?? null));
        // The second pipe is not called.
        self::assertSame('(*_*)', (
            $this->server['__test.pipe.second'] ?? null
        ));
    }

    public async function testThenMethodInputValue(): Awaitable<void> {
        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->through(vec[
                async ($_value, $next) ==> {
                    $value = await $next('::not_foo::');
                    $this->server['__test.pipe.return'] = $value;
                    return 'pipe::'.$value;
                },
            ])
            ->then(async $piped ==> {
                $this->server['__test.then.arg'] = $piped;
                return 'then'.$piped;
            });

        self::assertSame('pipe::then::not_foo::', $result);
        self::assertSame('::not_foo::', (
            $this->server['__test.then.arg'] ?? null
        ));
    }

    public async function testPipelineThenReturnMethodRunsPipelineThenReturnsPassable(
    ): Awaitable<void> {
        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->through(vec[$this->pipeOne<string>()])
            ->thenReturn();

        self::assertSame('foo', $result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));
    }

    public async function testPipelineConditionable(): Awaitable<void> {
        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->when(
                true,
                ($pipeline, $_) ==>
                    $pipeline->pipe(vec[$this->pipeOne<string>()]),
            )
            ->then(async $piped ==> $piped);

        self::assertSame('foo', $result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));

        $this->server['__test.pipe.one'] = null;
        $result = await (new Pipeline<string, string>())
            ->send('foo')
            ->when(
                false,
                ($pipeline, $_) ==>
                    $pipeline->pipe(vec[$this->pipeOne<string>()]),
            )
            ->then(async $piped ==> $piped);

        self::assertSame('foo', $result);
        self::assertNull(($this->server['__test.pipe.one'] ?? null));
    }

    public async function testPipelineFinally(): Awaitable<void> {
        $pipeTwo = async (
            string $piped,
            Destination<string, ?string> $next,
        ) ==> {
            $this->server['__test.pipe.two'] = $piped;
            await $next($piped);
            return null;
        };

        $result = await (new Pipeline<string, ?string>())
            ->send('foo')
            ->through(vec[
                async (string $piped, Destination<string, ?string> $next) ==> {
                    $this->server['__test.pipe.one'] = $piped;
                    return await $next($piped);
                },
                $pipeTwo,
            ])
            ->finally(async $piped ==> {
                $this->server['__test.pipe.finally'] = $piped;
            })
            ->then(async $piped ==> $piped);

        self::assertNull($result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));
        self::assertSame('foo', ($this->server['__test.pipe.two'] ?? null));
        self::assertSame('foo', ($this->server['__test.pipe.finally'] ?? null));
    }

    public async function testPipelineFinallyMethodWhenChainIsStopped(
    ): Awaitable<void> {
        $pipeTwo = async (
            string $piped,
            Destination<string, ?string> $_next,
        ) ==> {
            $this->server['__test.pipe.two'] = $piped;
            return null;
        };

        $result = await (new Pipeline<string, ?string>())
            ->send('foo')
            ->through(vec[
                async (string $piped, Destination<string, ?string> $next) ==> {
                    $this->server['__test.pipe.one'] = $piped;
                    return await $next($piped);
                },
                $pipeTwo,
            ])
            ->finally(async $piped ==> {
                $this->server['__test.pipe.finally'] = $piped;
            })
            ->then(async $piped ==> $piped);

        self::assertNull($result);
        self::assertSame('foo', ($this->server['__test.pipe.one'] ?? null));
        self::assertSame('foo', ($this->server['__test.pipe.two'] ?? null));
        self::assertSame('foo', ($this->server['__test.pipe.finally'] ?? null));
    }

    public async function testPipelineFinallyOrder(): Awaitable<void> {
        $std = new PipelineTestValue();

        $result = await (new Pipeline<PipelineTestValue, PipelineTestValue>())
            ->send($std)
            ->through(vec[
                async (PipelineTestValue $std, ValueNext $next) ==> {
                    $std->value = 1;
                    return await $next($std);
                },
                async (PipelineTestValue $std, ValueNext $next) ==> {
                    $std->value++;
                    return await $next($std);
                },
            ])
            ->finally(async $std ==> {
                self::assertSame(3, $std->value);
                $std->value++;
            })
            ->then(async $std ==> {
                $std->value++;
                return $std;
            });

        self::assertSame(4, $std->value);
        self::assertSame(4, $result->value);
    }

    public async function testPipelineFinallyWhenExceptionOccurs(
    ): Awaitable<void> {
        $std = new PipelineTestValue();

        try {
            await (new Pipeline<PipelineTestValue, PipelineTestValue>())
                ->send($std)
                ->through(vec[
                    async (PipelineTestValue $std, ValueNext $next) ==> {
                        $std->value = 1;
                        return await $next($std);
                    },
                    async (PipelineTestValue $std, ValueNext $_next) ==> {
                        throw new \Exception(
                            'My Exception: '.(string)$std->value,
                        );
                    },
                ])
                ->finally(async $std ==> {
                    self::assertSame(1, $std->value);
                    $std->value++;
                })
                ->then(async $std ==> {
                    $std->value = 0;
                    return $std;
                });
        } catch (\Exception $e) {
            self::assertSame('My Exception: 1', $e->getMessage());
            self::assertSame(2, $std->value);
            return;
        }
        self::fail(
            'Failed asserting that exception of type Exception is thrown.',
        );
    }
}

type ValueNext = Destination<PipelineTestValue, PipelineTestValue>;

final class PipelineTestValue {
    public int $value = 0;
}

final class PipelineTestPipeOne {
    public function handle(
        PipelineTest $test,
        string $piped,
        Destination<string, string> $next,
    ): Awaitable<string> {
        $test->record('__test.pipe.one', $piped);
        return $next($piped);
    }
}

<<__EntryPoint>>
async function laravel_pipeline_pipeline_test(): Awaitable<void> {
    await (new PipelineTest())->run();
}
