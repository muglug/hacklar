namespace Hacklar\Test\Laravel\Integration\Log;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Log\ContextLogProcessor as ContextLogProcessorContract
;
use type Illuminate\Log\Context\{ContextLogProcessor, Repository};
use type Illuminate\Log\Context\Events\{ContextDehydrating, ContextHydrated};
use type Illuminate\Log\LogManager;

/**
 * Port of laravel/framework tests/Integration/Log/ContextTest.php and
 * tests/Integration/Log/ContextIntegrationTest.php.
 *
 * There is no Context facade: each case uses a Repository bound in a fresh
 * global container. Context values are scalars, so stacks are read with
 * getStack() rather than get(), values serialize as JSON (the
 * serialization case checks JSON strings rather than PHP's serialize
 * format) and the cases that put arrays, objects, enums, closures or
 * models into the context are left out (test_it_can_set_values keeps its
 * scalar values; test_throws_when_pushing_to_non_list_array,
 * test_throws_when_popping_from_non_list_array,
 * test_throws_when_popping_from_hidden_non_list_array, the *_with_closures
 * stack cases (test_it_can_check_if_value_is_in_context_stack_with_closures,
 * test_it_can_check_if_value_is_in_hidden_context_stack_with_closures), test_it_handles_eloquent, the deleted-model and
 * incomplete-class cases). Log lines are this port's text format, with the
 * context in their "extra" field; Monolog's placeholder replacement and
 * channel names are not ported, so the logging cases check the extra
 * field only. Also left out: test_it_adds_context_to_logged_exceptions
 * (the exception handler logs through its own logger),
 * test_uses_closure_for_context_processor and
 * test_can_rebind_to_separate_class (the processor contract is bound to a
 * class implementing it, not to a closure or a class name).
 */
final class ContextTest extends TestCase {
    private string $path = '';

    <<__Override>>
    protected function setUp(): void {
        $app = new Container();
        $app->singleton<Repository>($_ ==> new Repository());
        Container::setInstance($app);
        $this->path = \sys_get_temp_dir().
            '/laravel-context-'.
            \bin2hex(\random_bytes(6)).
            '.log';
    }

    <<__Override>>
    protected function tearDown(): void {
        if (\is_file($this->path)) \unlink($this->path);
        Container::getInstance()->get<Repository>()
            ->handleUnserializeExceptionsUsing(null);
    }

    private static function context(): Repository {
        return Container::getInstance()->get<Repository>();
    }

    public function test_it_can_set_values(): void {
        $values = dict[
            'string' => 'string',
            'bool' => false,
            'int' => 5,
            'float' => 5.5,
            'null' => null,
        ];
        foreach ($values as $type => $value)
            self::context()->add($type, $value);
        foreach ($values as $type => $value)
            self::assertSame($value, self::context()->get($type));
    }

    public function test_it_can_add_values_when_not_already_present(): void {
        self::context()->addIf('foo', 1);
        self::assertSame(1, self::context()->get('foo'));
        self::context()->addIf('foo', 2);
        self::assertSame(1, self::context()->get('foo'));
    }

    public async function test_it_can_listen_to_the_hydrating_event(
    ): Awaitable<void> {
        $events = new \Illuminate\Events\Dispatcher<
            \Illuminate\Log\Context\ContextEvent,
        >();
        $context = new Repository($events);
        $context->add('one', 1)->add('two', 2);
        $context->hydrated((Repository $_) ==> {
            $context->add('two', 99);
            $context->add('three', 3);
        });
        await $events->dispatch(new ContextHydrated($context));
        self::assertSame(1, $context->get('one'));
        self::assertSame(99, $context->get('two'));
        self::assertSame(3, $context->get('three'));
    }

    public async function test_it_can_listen_to_the_dehydrated_event(
    ): Awaitable<void> {
        $events = new \Illuminate\Events\Dispatcher<
            \Illuminate\Log\Context\ContextEvent,
        >();
        $context = new Repository($events);
        $context->add('one', 1)->add('two', 2);
        $context->dehydrating((Repository $_) ==> {
            $context->add('two', 99);
            $context->add('three', 3);
        });
        await $events->dispatch(new ContextDehydrating($context));
        self::assertSame(1, $context->get('one'));
        self::assertSame(99, $context->get('two'));
        self::assertSame(3, $context->get('three'));
    }

    public async function test_it_can_modify_context_while_dehydrating_without_impacting_global_instance(
    ): Awaitable<void> {
        $context = self::context();
        $context->add('one', 1);
        $context->dehydrating((Repository $copy) ==> {
            $copy->add('one', 99);
        });
        $dehydrated = await $context->dehydrate();
        self::assertSame(1, $context->get('one'));
        await $context->hydrate($dehydrated);
        self::assertSame(99, $context->get('one'));
    }

    public async function test_dehydrate_returns_null_when_empty(
    ): Awaitable<void> {
        self::assertNull(await self::context()->dehydrate());
    }

    public async function test_hydrating_null_triggers_hydrating_event(
    ): Awaitable<void> {
        $called = new \HH\Lib\Ref(false);
        self::context()->hydrated((Repository $_) ==> {
            $called->value = true;
        });
        await self::context()->hydrate(null);
        self::assertTrue($called->value);
    }

    public async function test_it_can_serialize_values(): Awaitable<void> {
        $context = self::context();
        $context->add('string', 'string')
            ->add('bool', false)
            ->add('int', 5)
            ->add('float', 5.5)
            ->add('null', null)
            ->push('array', 1, 2, 3)
            ->addHidden('number', 55);

        $dehydrated = await $context->dehydrate();

        self::assertEquals(
            shape(
                'data' => dict[
                    'string' => '"string"',
                    'bool' => 'false',
                    'int' => '5',
                    'float' => '5.5',
                    'null' => 'null',
                    'array' => '[1,2,3]',
                ],
                'hidden' => dict['number' => '55'],
            ),
            $dehydrated,
        );

        $context->flush();
        self::assertNull($context->get('string'));

        await $context->hydrate($dehydrated);

        self::assertSame('string', $context->get('string'));
        self::assertFalse($context->get('bool'));
        self::assertSame(5, $context->get('int'));
        self::assertSame(5.5, $context->get('float'));
        self::assertNull($context->get('null'));
        self::assertSame(vec[1, 2, 3], $context->getStack('array'));
        self::assertSame(55, $context->getHidden('number'));
    }

    public function test_it_can_push_to_list(): void {
        self::context()->push('breadcrumbs', 'foo');
        self::context()->push('breadcrumbs', 'bar');
        self::context()->push('breadcrumbs', 'baz', 'qux');
        self::assertSame(
            vec['foo', 'bar', 'baz', 'qux'],
            self::context()->getStack('breadcrumbs'),
        );
    }

    public function test_throws_when_pushing_to_non_array(): void {
        self::context()->add('breadcrumbs', 'foo');
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::context()->push('breadcrumbs', 'bar'),
            'Unable to push value onto context stack for key [breadcrumbs].',
        );
    }

    public function test_it_can_pop_from_list(): void {
        self::context()->push('breadcrumbs', 'foo', 'bar');
        self::assertSame('bar', self::context()->pop('breadcrumbs'));
        self::assertSame('foo', self::context()->pop('breadcrumbs'));
        self::assertSame(vec[], self::context()->getStack('breadcrumbs'));
    }

    public function test_throws_when_popping_from_empty_list(): void {
        self::context()->push('breadcrumbs', 'bar');
        self::context()->pop('breadcrumbs');
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::context()->pop('breadcrumbs'),
            'Unable to pop value from context stack for key [breadcrumbs].',
        );
    }

    public function test_throws_when_popping_from_missing_key(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::context()->pop('breadcrumbs'),
            'Unable to pop value from context stack for key [breadcrumbs].',
        );
    }

    public function test_it_can_pop_from_hidden_list(): void {
        self::context()->pushHidden('breadcrumbs', 'foo', 'bar');
        self::assertSame('bar', self::context()->popHidden('breadcrumbs'));
        self::assertSame('foo', self::context()->popHidden('breadcrumbs'));
        self::assertSame(vec[], self::context()->getHiddenStack('breadcrumbs'));
    }

    public function test_throws_when_popping_from_empty_hidden_list(): void {
        self::context()->pushHidden('breadcrumbs', 'bar');
        self::context()->popHidden('breadcrumbs');
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::context()->popHidden('breadcrumbs'),
            'Unable to pop value from hidden context stack for key [breadcrumbs].',
        );
    }

    public function test_throws_when_popping_from_missing_hidden_key(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::context()->popHidden('breadcrumbs'),
            'Unable to pop value from hidden context stack for key [breadcrumbs].',
        );
    }

    public function test_it_can_check_if_context_has_been_set(): void {
        self::context()->add('foo', 'bar');
        self::context()->add('null', null);
        self::assertTrue(self::context()->has('foo'));
        self::assertTrue(self::context()->has('null'));
        self::assertFalse(self::context()->has('unset'));
    }

    public function test_it_can_check_if_context_is_missing(): void {
        self::context()->add('foo', 'bar');
        self::assertTrue(self::context()->missing('lorem'));
        self::assertFalse(self::context()->missing('foo'));
    }

    public function test_it_can_check_if_value_is_in_context_stack(): void {
        self::context()->push('foo', 'bar', 'lorem');
        self::assertTrue(self::context()->stackContains('foo', 'bar'));
        self::assertTrue(self::context()->stackContains('foo', 'lorem'));
        self::assertFalse(
            self::context()->stackContains('foo', 'doesNotExist'),
        );
    }

    public function test_it_can_check_if_value_is_in_hidden_context_stack(
    ): void {
        self::context()->pushHidden('foo', 'bar', 'lorem');
        self::assertTrue(self::context()->hiddenStackContains('foo', 'bar'));
        self::assertTrue(self::context()->hiddenStackContains('foo', 'lorem'));
        self::assertFalse(
            self::context()->hiddenStackContains('foo', 'doesNotExist'),
        );
    }

    public function test_it_cannot_check_if_hidden_value_is_in_non_hidden_context_stack(
    ): void {
        self::context()->pushHidden('foo', 'bar', 'lorem');
        self::assertFalse(self::context()->stackContains('foo', 'bar'));
    }

    public function test_it_can_get_all_values(): void {
        self::context()->add('foo', 'bar');
        self::context()->add('null', null);
        self::assertSame(
            dict['foo' => 'bar', 'null' => null],
            self::context()->all(),
        );
    }

    public function test_it_silently_ignores_unset_values(): void {
        self::assertNull(self::context()->get('foo'));
        self::assertFalse(self::context()->has('foo'));
        self::assertSame(dict[], self::context()->all());
    }

    public function test_it_is_simple_key_value_system(): void {
        self::context()->add('parent.child', 5);
        self::assertNull(self::context()->get('parent'));
        self::assertSame(5, self::context()->get('parent.child'));
    }

    public function test_it_can_retrieve_subset_of_context(): void {
        self::context()->add('parent.child.1', 5);
        self::context()->add('parent.child.2', 6);
        self::context()->add('another', 7);
        self::assertSame(
            dict['parent.child.1' => 5, 'parent.child.2' => 6],
            self::context()->only(vec['parent.child.1', 'parent.child.2']),
        );
    }

    public function test_it_can_exclude_subset_of_context(): void {
        self::context()->add('parent.child.1', 5);
        self::context()->add('parent.child.2', 6);
        self::context()->add('another', 7);
        self::assertSame(
            dict['another' => 7],
            self::context()->except(vec['parent.child.1', 'parent.child.2']),
        );
    }

    public function test_it_can_exclude_subset_of_hidden_context(): void {
        self::context()->addHidden('parent.child.1', 5);
        self::context()->addHidden('parent.child.2', 6);
        self::context()->addHidden('another', 7);
        self::assertSame(
            dict['another' => 7],
            self::context()->exceptHidden(
                vec['parent.child.1', 'parent.child.2'],
            ),
        );
    }

    public function test_it_adds_context_to_logging(): void {
        self::context()->add('trace_id', 'expected-trace-id');
        self::context()->add('foo.bar', 123);
        self::context()->push('bar.baz', 456);
        self::context()->push('bar.baz', 789);

        $this->logger()->info(
            'My name is {name}',
            dict['name' => 'Tim', 'framework' => 'Laravel'],
        );

        $log = \HH\Lib\Str\trim((string)\file_get_contents($this->path));
        self::assertStringContainsString(
            ' context={"name":"Tim","framework":"Laravel"}',
            $log,
        );
        self::assertStringContainsString(
            ' extra={"trace_id":"expected-trace-id","foo.bar":123,"bar.baz":[456,789]}',
            $log,
        );
    }

    public function test_it_doesnt_override_log_instance_context(): void {
        self::context()->add('name', 'James');
        $this->logger()->info('My name is {name}', dict['name' => 'Tim']);
        $log = \HH\Lib\Str\trim((string)\file_get_contents($this->path));
        self::assertStringContainsString(
            ' context={"name":"Tim"} extra={"name":"James"}',
            $log,
        );
    }

    // The message keeps its placeholder; the context lands in the line's
    // extra field rather than being interpolated.
    public function test_it_doesnt_allow_context_to_be_used_as_parameters(
    ): void {
        self::context()->add('name', 'James');
        $this->logger()->info('My name is {name}');
        $log = \file_get_contents($this->path) as string;
        self::assertStringContainsString('My name is {name}', $log);
        self::assertStringNotContainsString('My name is James', $log);
        self::assertStringContainsString('"name":"James"', $log);
    }

    public function test_does_not_add_hidden_context_to_logging(): void {
        self::context()->addHidden('hidden_data', 'hidden_data');
        $this->logger()->info(
            'My name is {name}',
            dict['name' => 'Tim', 'framework' => 'Laravel'],
        );
        self::assertStringNotContainsString(
            'hidden_data',
            \file_get_contents($this->path) as string,
        );
    }

    public function test_it_can_add_hidden(): void {
        $context = self::context();
        $context->addHidden('foo', 'data');
        self::assertFalse($context->has('foo'));
        self::assertTrue($context->hasHidden('foo'));
        self::assertNull($context->get('foo'));
        self::assertSame('data', $context->getHidden('foo'));
        self::assertSame(
            dict['foo' => 'data'],
            $context->onlyHidden(vec['foo']),
        );

        $context->forgetHidden('foo');
        self::assertFalse($context->has('foo'));
        self::assertFalse($context->hasHidden('foo'));
        self::assertNull($context->get('foo'));
        self::assertNull($context->getHidden('foo'));

        $context->pushHidden('foo', 1);
        $context->pushHidden('foo', 2);
        self::assertSame(vec[1, 2], $context->getHiddenStack('foo'));

        $context->addHidden('foo', 'bar');
        self::assertThrows(
            \RuntimeException::class,
            () ==> $context->pushHidden('foo', 2),
            'Unable to push value onto hidden context stack for key [foo].',
        );
    }

    public function test_it_can_pull(): void {
        self::context()->add('foo', 'data');
        self::assertSame('data', self::context()->pull('foo'));
        self::assertNull(self::context()->get('foo'));
        self::context()->addHidden('foo', 'data');
        self::assertSame('data', self::context()->pullHidden('foo'));
        self::assertNull(self::context()->getHidden('foo'));
    }

    public function test_scope_sets_keys_and_restores(): void {
        $context = self::context();
        $inClosure = new \HH\Lib\Ref(dict[]);
        $context->add('key1', 'value1');
        $context->add('key2', 123);
        $context->addHidden('hiddenKey1', 'hello');
        $context->addHidden('hiddenKey2', 'world');
        self::assertThrows(
            \Exception::class,
            () ==> $context->scope(
                () ==> {
                    $inClosure->value = dict[
                        'data' => $context->all(),
                        'hidden' => $context->allHidden(),
                    ];
                    throw new \Exception('test_with_sets_keys_and_restores');
                },
                dict['key1' => 'with', 'key3' => 'also-with'],
                dict['hiddenKey3' => 'foobar'],
            ),
        );
        self::assertEquals(
            dict[
                'data' => dict[
                    'key1' => 'with',
                    'key2' => 123,
                    'key3' => 'also-with',
                ],
                'hidden' => dict[
                    'hiddenKey1' => 'hello',
                    'hiddenKey2' => 'world',
                    'hiddenKey3' => 'foobar',
                ],
            ],
            $inClosure->value,
        );
        self::assertEquals(
            dict['key1' => 'value1', 'key2' => 123],
            $context->all(),
        );
        self::assertEquals(
            dict['hiddenKey1' => 'hello', 'hiddenKey2' => 'world'],
            $context->allHidden(),
        );
    }

    public function test_it_increments_a_counter(): void {
        self::context()->increment('foo');
        self::assertSame(1, self::context()->get('foo'));
        self::context()->increment('foo');
        self::assertSame(2, self::context()->get('foo'));
    }

    public function test_it_custom_increments_a_counter(): void {
        self::context()->increment('foo', 2);
        self::assertSame(2, self::context()->get('foo'));
        self::context()->increment('foo', 3);
        self::assertSame(5, self::context()->get('foo'));
    }

    public function test_it_decrements_a_counter(): void {
        self::context()->increment('foo');
        self::context()->decrement('foo');
        self::assertSame(0, self::context()->get('foo'));
    }

    public function test_it_custom_decrements_a_counter(): void {
        self::context()->increment('foo', 2);
        self::context()->decrement('foo', 2);
        self::assertSame(0, self::context()->get('foo'));
    }

    public function test_it_remembers_a_value(): void {
        self::assertSame(1, self::context()->remember('int', () ==> 1));
        $runs = new \HH\Lib\Ref(0);
        $closure = () ==> {
            $runs->value++;
            return 'bar';
        };
        self::assertSame('bar', self::context()->remember('foo', $closure));
        self::assertSame('bar', self::context()->get('foo'));
        self::context()->remember('foo', $closure);
        self::assertSame(1, $runs->value);
    }

    public function test_it_remembers_a_hidden_value(): void {
        self::assertSame(1, self::context()->rememberHidden('int', () ==> 1));
        $runs = new \HH\Lib\Ref(0);
        $closure = () ==> {
            $runs->value++;
            return 'bar';
        };
        self::assertSame(
            'bar',
            self::context()->rememberHidden('foo', $closure),
        );
        self::assertSame('bar', self::context()->getHidden('foo'));
        self::context()->rememberHidden('foo', $closure);
        self::assertSame(1, $runs->value);
    }

    // ContextIntegrationTest::test_it_can_hydrate_null.
    public async function test_it_can_hydrate_null(): Awaitable<void> {
        await self::context()->hydrate(null);
        self::assertSame(dict[], self::context()->all());
    }

    // ContextIntegrationTest::test_it_throws_generic_unserialize_exceptions.
    public async function test_it_throws_generic_unserialize_exceptions(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> self::context()->hydrate(shape(
                'data' => dict['model' => 'bad data'],
                'hidden' => dict[],
            )),
            'Unable to unserialize context value [model].',
        );
    }

    // ContextIntegrationTest::test_it_can_handle_unserialize_exceptions_manually.
    public async function test_it_can_handle_unserialize_exceptions_manually(
    ): Awaitable<void> {
        self::context()->handleUnserializeExceptionsUsing(
            ($_e, $key, $value, $hidden) ==> {
                if ($key === 'model') {
                    self::assertSame('bad data', $value);
                    self::assertFalse($hidden);
                    return 'replaced value 1';
                }
                self::assertSame('more bad data', $value);
                self::assertTrue($hidden);
                return 'replaced value 2';
            },
        );
        await self::context()->hydrate(shape(
            'data' => dict['model' => 'bad data'],
            'hidden' => dict['other' => 'more bad data'],
        ));
        self::assertSame('replaced value 1', self::context()->get('model'));
        self::assertSame(
            'replaced value 2',
            self::context()->getHidden('other'),
        );
    }

    // A "single" channel writing to this case's file, with the context
    // processor bound as ContextServiceProvider binds it.
    private function logger(): \Illuminate\Log\Logger {
        $app = Container::getInstance();
        $app->bind<ContextLogProcessorContract>(
            $_ ==> new ContextLogProcessor(),
        );
        $app->instance<Config>(new Config(dict[
            'logging' => dict[
                'channels' => dict[
                    'single' =>
                        dict['driver' => 'single', 'path' => $this->path],
                ],
            ],
        ]));
        return (new LogManager($app))->channel('single');
    }
}

<<__EntryPoint>>
async function laravel_integration_log_context_test(): Awaitable<void> {
    await (new ContextTest())->run();
}
